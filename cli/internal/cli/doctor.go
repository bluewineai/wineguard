package cli

import (
	"encoding/json"
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"

	"github.com/spf13/cobra"

	"wineguard/cli/internal/config"
	"wineguard/cli/internal/daemon"
	"wineguard/cli/internal/hooks"
	"wineguard/cli/internal/policy"
	"wineguard/cli/internal/state"
	"wineguard/cli/internal/ui"
)

type DoctorCheck struct {
	Name   string `json:"name"`
	Status string `json:"status"` // "PASS", "WARN", "FAIL", "FIXED"
	Detail string `json:"detail"`
}

func RunDoctor(rootDir string, fix bool) ([]DoctorCheck, bool) {
	var checks []DoctorCheck
	allOK := true

	// 1. CLI binary permissions & macOS code signature
	exePath, exeErr := os.Executable()
	if exeErr != nil {
		checks = append(checks, DoctorCheck{Name: "binary", Status: "WARN", Detail: exeErr.Error()})
	} else {
		info, sErr := os.Stat(exePath)
		permOK := sErr == nil && info.Mode().Perm()&0o111 != 0
		if !permOK && fix {
			if os.Chmod(exePath, 0o755) == nil {
				permOK = true
			}
		}
		sigStatus := "PASS"
		modePerm := os.FileMode(0)
		if info != nil {
			modePerm = info.Mode().Perm()
		}
		sigDetail := fmt.Sprintf("%s (mode %o)", exePath, modePerm)
		if runtime.GOOS == "darwin" {
			if out, err := exec.Command("codesign", "-v", exePath).CombinedOutput(); err != nil {
				if fix {
					if err2 := exec.Command("codesign", "--force", "--sign", "-", exePath).Run(); err2 == nil {
						sigStatus = "FIXED"
						sigDetail += " (re-signed ad-hoc)"
					} else {
						sigStatus = "WARN"
						sigDetail += " (unsigned: " + strings.TrimSpace(string(out)) + ")"
					}
				} else {
					sigStatus = "WARN"
					sigDetail += " (codesign check failed; run with --fix)"
				}
			}
		}
		if !permOK {
			sigStatus = "FAIL"
			allOK = false
		}
		checks = append(checks, DoctorCheck{Name: "binary", Status: sigStatus, Detail: sigDetail})
	}

	// 2. Git repository & Wineguard vault
	if _, gErr := os.Stat(filepath.Join(rootDir, ".git")); gErr == nil {
		checks = append(checks, DoctorCheck{Name: "git", Status: "PASS", Detail: "git repository detected"})
	} else {
		checks = append(checks, DoctorCheck{Name: "git", Status: "WARN", Detail: "not a git repository"})
	}

	objectsDir := filepath.Join(rootDir, ".wineguard", "objects")
	journalPath := filepath.Join(rootDir, ".wineguard", "journal.vault")
	_, objErr := os.Stat(objectsDir)
	_, jrnErr := os.Stat(journalPath)
	if objErr == nil && jrnErr == nil {
		checks = append(checks, DoctorCheck{Name: "vault", Status: "PASS", Detail: ".wineguard/objects & journal.vault present"})
	} else if fix {
		if initErr := state.NewEngine(rootDir).Init(); initErr != nil {
			checks = append(checks, DoctorCheck{Name: "vault", Status: "FAIL", Detail: initErr.Error()})
			allOK = false
		} else {
			checks = append(checks, DoctorCheck{Name: "vault", Status: "FIXED", Detail: "initialized .wineguard/ vault & shadow object store"})
		}
	} else {
		checks = append(checks, DoctorCheck{Name: "vault", Status: "WARN", Detail: "missing .wineguard/objects or journal.vault (run `wineguard init` or `wineguard doctor --fix`)"})
	}

	// 3. Daemon socket liveness
	sockPath := daemonSockPath()
	conn, dialErr := net.DialTimeout("unix", sockPath, 300*time.Millisecond)
	if dialErr == nil {
		_ = conn.Close()
		checks = append(checks, DoctorCheck{Name: "daemon.sock", Status: "PASS", Detail: "responsive at " + sockPath})
	} else if fix {
		daemon.EnsureDaemonRunning()
		if daemon.IsDaemonRunning() {
			checks = append(checks, DoctorCheck{Name: "daemon.sock", Status: "FIXED", Detail: "restarted background daemon"})
		} else {
			checks = append(checks, DoctorCheck{Name: "daemon.sock", Status: "WARN", Detail: "daemon launch attempted; run `wineguard daemon start` if still offline"})
		}
	} else {
		checks = append(checks, DoctorCheck{Name: "daemon.sock", Status: "WARN", Detail: "offline (run `wineguard daemon start` or `wineguard doctor --fix`)"})
	}

	// 4. wineguard.yaml & CEL rule compilation
	cfg, cfgErr := config.LoadPolicy(rootDir)
	if cfgErr != nil {
		checks = append(checks, DoctorCheck{Name: "wineguard.yaml", Status: "FAIL", Detail: cfgErr.Error()})
		allOK = false
	} else if _, celErr := policy.NewCELEngine(cfg); celErr != nil {
		checks = append(checks, DoctorCheck{Name: "wineguard.yaml", Status: "FAIL", Detail: "CEL compile error: " + celErr.Error()})
		allOK = false
	} else {
		checks = append(checks, DoctorCheck{Name: "wineguard.yaml", Status: "PASS", Detail: fmt.Sprintf("mode=%s, %d CEL rule(s) valid", cfg.Mode, len(cfg.Rules))})
	}

	// 5. Hooks & MCP wrappers
	claudePath := filepath.Join(rootDir, ".claude", "settings.json")
	cursorPath := filepath.Join(rootDir, ".cursor", "hooks.json")
	windsurfPath := filepath.Join(rootDir, ".windsurf", "hooks.json")
	geminiPath := filepath.Join(rootDir, ".gemini", "settings.json")
	mcpPath := filepath.Join(rootDir, ".mcp.json")
	claudeRaw, _ := os.ReadFile(claudePath)
	cursorRaw, _ := os.ReadFile(cursorPath)
	windsurfRaw, _ := os.ReadFile(windsurfPath)
	geminiRaw, _ := os.ReadFile(geminiPath)
	hooksOK := strings.Contains(string(claudeRaw), "wineguard hook claude") &&
		strings.Contains(string(cursorRaw), "wineguard hook cursor") &&
		strings.Contains(string(windsurfRaw), "wineguard hook windsurf") &&
		strings.Contains(string(geminiRaw), "wineguard hook gemini")
	if !hooksOK && fix {
		_ = hooks.MergeClaudeSettings(claudePath)
		_ = hooks.MergeCursorHooks(cursorPath)
		_ = hooks.MergeWindsurfHooks(windsurfPath)
		_ = hooks.MergeGeminiSettings(geminiPath)
		_, _ = hooks.WrapMCPServers(mcpPath)
		_, _ = hooks.WrapMCPServers(claudePath)
		_, _ = hooks.WrapMCPServers(filepath.Join(rootDir, ".cursor", "mcp.json"))
		_, _ = hooks.WrapMCPServers(filepath.Join(rootDir, ".windsurf", "mcp_config.json"))
		_, _ = hooks.WrapMCPServers(geminiPath)
		checks = append(checks, DoctorCheck{Name: "hooks", Status: "FIXED", Detail: "re-merged Claude, Cursor, Windsurf, Gemini, and MCP hooks"})
	} else if hooksOK {
		checks = append(checks, DoctorCheck{Name: "hooks", Status: "PASS", Detail: "Claude, Cursor, Windsurf & Gemini hooks wired"})
	} else {
		checks = append(checks, DoctorCheck{Name: "hooks", Status: "WARN", Detail: "missing agent hooks (run `wineguard doctor --fix`)"})
	}

	return checks, allOK
}

func daemonSockPath() string {
	home, err := os.UserHomeDir()
	if err != nil {
		return filepath.Join(os.TempDir(), ".wineguard", "daemon.sock")
	}
	return filepath.Join(home, ".wineguard", "daemon.sock")
}

func addDoctorCmds(root *cobra.Command) {
	var fix bool
	doctorCmd := &cobra.Command{
		Use:   "doctor [--fix]",
		Short: "Audit and auto-repair Wineguard binary, vault, daemon, CEL policy, and hooks",
		RunE: func(cmd *cobra.Command, args []string) error {
			checks, ok := RunDoctor(repoRoot(), fix)
			if flagJSON {
				raw, _ := json.MarshalIndent(checks, "", "  ")
				fmt.Println(string(raw))
				if !ok {
					return fmt.Errorf("doctor found failing checks")
				}
				return nil
			}
			var rows [][]string
			for _, c := range checks {
				rows = append(rows, []string{c.Name, ui.Pill(c.Status), c.Detail})
			}
			fmt.Println(ui.Bold("Wineguard Doctor"))
			fmt.Println(ui.RenderTable([]string{"CHECK", "STATUS", "DETAIL"}, rows, nil))
			if !ok {
				return fmt.Errorf("one or more checks failed")
			}
			return nil
		},
	}
	doctorCmd.Flags().BoolVar(&fix, "fix", false, "Automatically repair detected issues")
	root.AddCommand(doctorCmd)
}
