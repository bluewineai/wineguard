package cli

import (
	"bufio"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/spf13/cobra"
	"gopkg.in/yaml.v3"

	"wineguard/cli/internal/config"
	"wineguard/cli/internal/daemon"
	"wineguard/cli/internal/hooks"
	"wineguard/cli/internal/mcp"
	"wineguard/cli/internal/policy"
	"wineguard/cli/internal/signals"
	"wineguard/cli/internal/state"
	"wineguard/cli/internal/telemetry"
	"wineguard/cli/pkg/types"
)

func syncHiddenPolicyCopy(repoDir string, cfg *types.PolicyConfig) {
	hiddenPath := filepath.Join(repoDir, ".wineguard", config.ConfigFileName)
	if _, err := os.Stat(hiddenPath); err == nil {
		if data, mErr := yaml.Marshal(cfg); mErr == nil {
			_ = os.WriteFile(hiddenPath, data, 0o644)
		}
	}
}

func savePolicySync(repoDir string, cfg *types.PolicyConfig) error {
	if err := config.SavePolicy(repoDir, cfg); err != nil {
		return err
	}
	syncHiddenPolicyCopy(repoDir, cfg)
	return nil
}

func addRuntimeCmds(root *cobra.Command) {

	var initOffline bool
	initCmd := &cobra.Command{
		Use:   "init [path]",
		Short: "Initialize Wineguard in a repository (.wineguard/, policy, and hooks)",
		Args:  cobra.MaximumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			_ = initOffline
			target := repoRoot()
			if len(args) > 0 && strings.TrimSpace(args[0]) != "" {
				abs, err := filepath.Abs(args[0])
				if err != nil {
					return err
				}
				target = abs
			}
			eng := state.NewEngine(target)
			if err := eng.Init(); err != nil {
				return err
			}

			policyPath := filepath.Join(target, config.ConfigFileName)
			var cfg *types.PolicyConfig
			if _, statErr := os.Stat(policyPath); os.IsNotExist(statErr) {
				cfg = config.DefaultPolicyConfig()
			} else {
				var err error
				cfg, err = config.LoadPolicy(target)
				if err != nil {
					return err
				}
			}

			if err := savePolicySync(target, cfg); err != nil {
				return err
			}

			claudePath := filepath.Join(target, ".claude", "settings.json")
			cursorPath := filepath.Join(target, ".cursor", "hooks.json")
			windsurfPath := filepath.Join(target, ".windsurf", "hooks.json")
			geminiPath := filepath.Join(target, ".gemini", "settings.json")
			_ = hooks.MergeClaudeSettings(claudePath)
			_ = hooks.MergeCursorHooks(cursorPath)
			_ = hooks.MergeWindsurfHooks(windsurfPath)
			_ = hooks.MergeGeminiSettings(geminiPath)
			_, _ = hooks.WrapMCPServers(filepath.Join(target, ".mcp.json"))
			_, _ = hooks.WrapMCPServers(claudePath)
			_, _ = hooks.WrapMCPServers(filepath.Join(target, ".cursor", "mcp.json"))
			_, _ = hooks.WrapMCPServers(filepath.Join(target, ".windsurf", "mcp_config.json"))
			_, _ = hooks.WrapMCPServers(geminiPath)

			daemon.RegisterRepo(target, "")
			daemon.EnsureDaemonRunning()

			if flagJSON {
				_ = json.NewEncoder(os.Stdout).Encode(map[string]interface{}{
					"status":    "initialized",
					"repo_root": target,
				})
				return nil
			}
			fmt.Printf("Initialized Wineguard in %s\n", target)
			return nil
		},
	}
	initCmd.Flags().BoolVar(&initOffline, "offline", false, "Initialize in offline local-only mode")

	var statusShort bool
	statusCmd := &cobra.Command{
		Use:   "status [-s|--short]",
		Short: "Show Wineguard status for the current repository",
		RunE: func(cmd *cobra.Command, args []string) error {
			target := repoRoot()
			eng := state.NewEngine(target)
			if statusShort {
				out, err := eng.StatusShort()
				if err != nil {
					return err
				}
				if out != "" {
					fmt.Println(out)
				}
				return nil
			}

			cfg, err := config.LoadPolicy(target)
			mode := string(types.ModeEnforce)
			ruleCount := 0
			wsID, wsSlug := "", ""
			if err == nil && cfg != nil {
				if cfg.Mode != "" {
					mode = string(cfg.Mode)
				}
				ruleCount = len(cfg.Rules)
				wsID = cfg.WorkspaceID
				wsSlug = cfg.WorkspaceSlug
			}

			records, _ := eng.ReadJournal()
			var latestStep types.StepID
			blockedCount := 0
			for _, r := range records {
				latestStep = r.StepID
				if r.Decision == types.DecisionBlocked {
					blockedCount++
				}
			}
			mcpEntries, _ := mcp.ListLockedServers(target)
			_, conflictErr := eng.LoadConflictState()
			bs, bErr := eng.LoadBisectState()
			inBisect := bErr == nil && bs != nil && bs.Active
			running := daemon.IsDaemonRunning()
			watcherState := "OFFLINE"
			if running {
				watcherState = "ACTIVE"
			}

			if flagJSON {
				_ = json.NewEncoder(os.Stdout).Encode(map[string]interface{}{
					"repo_root":      target,
					"workspace_id":   wsID,
					"workspace_slug": wsSlug,
					"mode":           mode,
					"latest_step":    latestStep,
					"blocked_steps":  blockedCount,
					"rule_count":     ruleCount,
					"watcher":        watcherState,
					"daemon_running": running,
					"mcp_wrapped":    len(mcpEntries),
					"has_conflict":   conflictErr == nil,
					"in_bisect":      inBisect,
					"logged_in":      false,
					"license_valid":  false,
				})
				return nil
			}

			statusOut, statusErr := eng.Status()
			if statusErr == nil && statusOut != "" {
				fmt.Println(statusOut)
			} else {
				fmt.Printf("Wineguard Status\n  Repo          : %s\n  Mode          : %s\n", target, mode)
			}
			daemonState := "offline"
			if running {
				daemonState = "active"
			}
			fmt.Printf("  Daemon        : %s\n", daemonState)
			return nil
		},
	}
	statusCmd.Flags().BoolVarP(&statusShort, "short", "s", false, "Show working tree changes relative to HEAD")

	modeCmd := &cobra.Command{
		Use:   "mode [enforce|monitor|unrestricted]",
		Short: "View or switch Wineguard runtime enforcement mode",
		Args:  cobra.MaximumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			target := repoRoot()
			cfg, err := config.LoadPolicy(target)
			if err != nil {
				return err
			}
			if len(args) == 0 {
				if flagJSON {
					_ = json.NewEncoder(os.Stdout).Encode(map[string]string{"mode": string(cfg.Mode)})
					return nil
				}
				fmt.Println(string(cfg.Mode))
				return nil
			}
			next := types.RuntimeMode(strings.ToLower(strings.TrimSpace(args[0])))
			switch next {
			case types.ModeEnforce, types.ModeMonitor, types.ModeUnrestricted:
			default:
				return fmt.Errorf("invalid mode %q (expected enforce, monitor, or unrestricted)", args[0])
			}
			cfg.Mode = next
			if err := savePolicySync(target, cfg); err != nil {
				return err
			}
			if flagJSON {
				_ = json.NewEncoder(os.Stdout).Encode(map[string]string{"mode": string(cfg.Mode)})
				return nil
			}
			fmt.Printf("Mode set to %s\n", strings.ToUpper(string(cfg.Mode)))
			return nil
		},
	}

	validatePolicyFn := func(target string) error {
		cfg, err := config.LoadPolicy(target)
		if err != nil {
			if flagJSON {
				_ = json.NewEncoder(os.Stdout).Encode(map[string]interface{}{"valid": false, "error": err.Error()})
			}
			return err
		}
		if _, err := policy.NewCELEngine(cfg); err != nil {
			if flagJSON {
				_ = json.NewEncoder(os.Stdout).Encode(map[string]interface{}{"valid": false, "error": err.Error()})
			}
			return err
		}
		if flagJSON {
			_ = json.NewEncoder(os.Stdout).Encode(map[string]interface{}{
				"valid": true,
				"mode":  string(cfg.Mode),
				"rules": len(cfg.Rules),
			})
			return nil
		}
		fmt.Printf("Policy valid (%d rule(s), mode=%s)\n", len(cfg.Rules), cfg.Mode)
		return nil
	}

	configCmd := &cobra.Command{
		Use:   "config <list|validate|set>",
		Short: "Inspect, validate, or update wineguard.yaml configuration",
	}
	configCmd.AddCommand(
		&cobra.Command{
			Use:   "list",
			Short: "Print current wineguard.yaml configuration",
			RunE: func(cmd *cobra.Command, args []string) error {
				target := repoRoot()
				cfg, err := config.LoadPolicy(target)
				if err != nil {
					return err
				}
				if flagJSON {
					b, _ := json.MarshalIndent(cfg, "", "  ")
					fmt.Println(string(b))
					return nil
				}
				if raw, rErr := os.ReadFile(filepath.Join(target, config.ConfigFileName)); rErr == nil {
					fmt.Print(string(raw))
					return nil
				}
				b, err := yaml.Marshal(cfg)
				if err != nil {
					return err
				}
				fmt.Print(string(b))
				return nil
			},
		},
		&cobra.Command{
			Use:   "validate",
			Short: "Validate wineguard.yaml syntax and compile all CEL rules",
			RunE: func(cmd *cobra.Command, args []string) error {
				return validatePolicyFn(repoRoot())
			},
		},
		&cobra.Command{
			Use:   "set <key> <value>",
			Short: "Set a configuration field in wineguard.yaml",
			Args:  cobra.ExactArgs(2),
			RunE: func(cmd *cobra.Command, args []string) error {
				target := repoRoot()
				cfg, err := config.LoadPolicy(target)
				if err != nil {
					return err
				}
				k := strings.ToLower(strings.TrimSpace(args[0]))
				v := strings.TrimSpace(args[1])
				switch k {
				case "mode":
					m := types.RuntimeMode(strings.ToLower(v))
					if m != types.ModeEnforce && m != types.ModeMonitor && m != types.ModeUnrestricted {
						return fmt.Errorf("invalid mode %q", v)
					}
					cfg.Mode = m
				case "confirm_timeout":
					d, dErr := time.ParseDuration(v)
					if dErr != nil || d <= 0 {
						return fmt.Errorf("invalid duration %q", v)
					}
					cfg.ConfirmTimeout = v
					cfg.EscalationTimeoutSec = int(d.Seconds())
				case "escalation_timeout_sec":
					sec, sErr := strconv.Atoi(v)
					if sErr != nil || sec <= 0 {
						return fmt.Errorf("invalid seconds %q", v)
					}
					cfg.EscalationTimeoutSec = sec
					cfg.ConfirmTimeout = fmt.Sprintf("%ds", sec)
				case "on_timeout":
					cfg.OnTimeout = strings.ToLower(v)
				case "auto_checkpoint":
					b, bErr := strconv.ParseBool(v)
					if bErr != nil {
						return fmt.Errorf("invalid bool %q", v)
					}
					cfg.AutoCheckpoint = b
				default:
					return fmt.Errorf("unknown config key %q", args[0])
				}
				if err := savePolicySync(target, cfg); err != nil {
					return err
				}
				fmt.Printf("Set %s = %s\n", k, v)
				return nil
			},
		},
	)

	var testFile, testTool, testCmdStr string
	policyCmd := &cobra.Command{
		Use:   "policy <validate|test>",
		Short: "Validate or dry-run CEL policy rules",
	}
	policyTestCmd := &cobra.Command{
		Use:   "test",
		Short: "Simulate CEL policy evaluation for a file/tool/command",
		RunE: func(cmd *cobra.Command, args []string) error {
			target := repoRoot()
			cfg, err := config.LoadPolicy(target)
			if err != nil {
				return err
			}
			celEng, err := policy.NewCELEngine(cfg)
			if err != nil {
				return err
			}
			var sig types.SignalContext
			if strings.TrimSpace(testCmdStr) != "" {
				sig = signals.ExtractCommandSignals(testTool, testCmdStr, 0, false)
			} else {
				cat := types.CategoryWrite
				if strings.EqualFold(testTool, "Read") || strings.EqualFold(testTool, "read") {
					cat = types.CategoryRead
				}
				sig = signals.ExtractFileSignals(target, testTool, cat, testFile, 0, false)
			}
			res := celEng.Evaluate(sig)
			if flagJSON {
				b, _ := json.MarshalIndent(res, "", "  ")
				fmt.Println(string(b))
				return nil
			}
			fmt.Printf("Verdict: %s\n", res.Verdict)
			if res.MatchedRuleID != "" {
				fmt.Printf("Rule:    %s\n", res.MatchedRuleID)
			}
			if res.Message != "" {
				fmt.Printf("Reason:  %s\n", res.Message)
			}
			return nil
		},
	}
	policyTestCmd.Flags().StringVar(&testFile, "file", "", "Target file path")
	policyTestCmd.Flags().StringVar(&testTool, "tool", "Write", "Tool name (Read, Write, Edit, Bash)")
	policyTestCmd.Flags().StringVar(&testCmdStr, "cmd", "", "Shell command string")
	policyCmd.AddCommand(
		&cobra.Command{
			Use:   "validate",
			Short: "Validate wineguard.yaml and CEL rules",
			RunE: func(cmd *cobra.Command, args []string) error {
				return validatePolicyFn(repoRoot())
			},
		},
		policyTestCmd,
	)

	hookCmd := &cobra.Command{
		Use:   "hook [agent]",
		Short: "Handle IDE/agent pre- and post-tool lifecycle hooks",
		Args:  cobra.MaximumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			agent := "claude"
			if len(args) > 0 {
				agent = args[0]
			}
			rc := hooks.Handle(agent, repoRoot())
			if rc != 0 {
				return exitCodeError{code: rc, msg: ""}
			}
			return nil
		},
	}

	var mcpProxyName string
	mcpProxyCmd := &cobra.Command{
		Use:   "mcp-proxy [--name <server>] -- <command> [args...]",
		Short: "Wrap a STDIO MCP server with CEL policy checks and schema pinning",
		Args:  cobra.MinimumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			rc := mcp.RunProxyWithName(repoRoot(), mcpProxyName, args)
			if rc != 0 {
				return exitCodeError{code: rc, msg: ""}
			}
			return nil
		},
	}
	mcpProxyCmd.Flags().StringVar(&mcpProxyName, "name", "", "Logical server name key for schema lock")

	var mcpSubProxyName string
	mcpSubProxyCmd := &cobra.Command{
		Use:   "proxy [--name <server>] -- <command> [args...]",
		Short: "Wrap a STDIO MCP server with CEL policy checks and schema pinning",
		Args:  cobra.MinimumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			rc := mcp.RunProxyWithName(repoRoot(), mcpSubProxyName, args)
			if rc != 0 {
				return exitCodeError{code: rc, msg: ""}
			}
			return nil
		},
	}
	mcpSubProxyCmd.Flags().StringVar(&mcpSubProxyName, "name", "", "Logical server name key for schema lock")

	mcpCmd := &cobra.Command{
		Use:   "mcp",
		Short: "Inspect, proxy, or unlock MCP server schema locks",
	}
	mcpCmd.AddCommand(
		mcpSubProxyCmd,
		&cobra.Command{
			Use:   "list",
			Short: "List pinned MCP servers and schema hashes",
			RunE: func(cmd *cobra.Command, args []string) error {
				entries, err := mcp.ListLockedServers(repoRoot())
				if err != nil {
					return err
				}
				if flagJSON {
					if entries == nil {
						entries = []mcp.LockEntry{}
					}
					b, _ := json.MarshalIndent(entries, "", "  ")
					fmt.Println(string(b))
					return nil
				}
				if len(entries) == 0 {
					fmt.Println("No pinned MCP servers.")
					return nil
				}
				for _, e := range entries {
					stateStr := "PINNED"
					if e.Poisoned {
						stateStr = "POISONED"
					}
					hashPrefix := e.SchemaHash
					if len(hashPrefix) > 12 {
						hashPrefix = hashPrefix[:12]
					}
					fmt.Printf("%-10s %-14s tools=%-3d %s\n", stateStr, hashPrefix, e.ToolCount, e.ServerKey)
				}
				return nil
			},
		},
		&cobra.Command{
			Use:   "unlock [server-key]",
			Short: "Reset a poisoned MCP server lock",
			Args:  cobra.MaximumNArgs(1),
			RunE: func(cmd *cobra.Command, args []string) error {
				srv := "all"
				if len(args) > 0 {
					srv = args[0]
				}
				if err := mcp.UnlockServer(repoRoot(), srv); err != nil {
					return err
				}
				fmt.Println("Unlocked MCP server schema lock:", srv)
				return nil
			},
		},
		&cobra.Command{
			Use:   "verify",
			Short: "Verify no pinned MCP servers are currently poisoned",
			RunE: func(cmd *cobra.Command, args []string) error {
				entries, err := mcp.ListLockedServers(repoRoot())
				if err != nil {
					return err
				}
				for _, e := range entries {
					if e.Poisoned {
						return fmt.Errorf("MCP server poisoned: %s", e.ServerKey)
					}
				}
				fmt.Printf("Verified %d pinned MCP server(s).\n", len(entries))
				return nil
			},
		},
	)

	runCmd := &cobra.Command{
		Use:   "run -- <command> [args...]",
		Short: "Run a CLI agent or command with .env stripping and shadow checkpoints",
		Args:  cobra.MinimumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			rc := runWrapped(repoRoot(), args)
			if rc != 0 {
				return exitCodeError{code: rc, msg: ""}
			}
			return nil
		},
	}

	approveCmd := &cobra.Command{
		Use:   "approve",
		Short: "Approve a pending local confirmation prompt",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := daemon.SendLocalEscalationDecision(true); err != nil {
				return err
			}
			fmt.Println("Approved pending local confirmation.")
			return nil
		},
	}

	denyCmd := &cobra.Command{
		Use:   "deny",
		Short: "Deny a pending local confirmation prompt",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := daemon.SendLocalEscalationDecision(false); err != nil {
				return err
			}
			fmt.Println("Denied pending local confirmation.")
			return nil
		},
	}

	pauseCmd := &cobra.Command{
		Use:   "pause [duration]",
		Short: "Temporarily pause policy enforcement while keeping checkpoints",
		Args:  cobra.MaximumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			durStr := "15m"
			if len(args) > 0 {
				durStr = args[0]
			}
			dur, err := time.ParseDuration(durStr)
			if err != nil || dur <= 0 {
				return fmt.Errorf("invalid duration %q (e.g. 15m, 1h)", durStr)
			}
			until, err := config.SetPause(repoRoot(), dur)
			if err != nil {
				return err
			}
			fmt.Printf("Wineguard guardrails paused until %s.\n", until.Format(time.RFC3339))
			return nil
		},
	}

	resumeCmd := &cobra.Command{
		Use:   "resume",
		Short: "Resume policy enforcement immediately",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := config.ClearPause(repoRoot()); err != nil {
				return err
			}
			fmt.Println("Wineguard guardrails resumed.")
			return nil
		},
	}

	daemonCmd := &cobra.Command{
		Use:   "daemon [start|stop|status]",
		Short: "Run or control the local Wineguard background daemon",
		Args:  cobra.MaximumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			sub := "run"
			if len(args) > 0 {
				sub = strings.ToLower(strings.TrimSpace(args[0]))
			}
			switch sub {
			case "run":
				stopCh := make(chan struct{})
				sigCh := make(chan os.Signal, 2)
				signal.Notify(sigCh, os.Interrupt, syscall.SIGTERM)
				go func() {
					<-sigCh
					close(stopCh)
				}()
				return daemon.RunDaemon(stopCh)
			case "start":
				daemon.EnsureDaemonRunning()
				if daemon.IsDaemonRunning() {
					fmt.Println("Wineguard daemon is active.")
					return nil
				}
				return fmt.Errorf("failed to start Wineguard daemon")
			case "stop":
				daemon.StopAndUninstallService()
				_ = os.Remove(daemon.SocketPath())
				fmt.Println("Wineguard daemon stopped.")
				return nil
			case "status":
				alive := daemon.IsDaemonRunning()
				if flagJSON {
					_ = json.NewEncoder(os.Stdout).Encode(map[string]bool{"running": alive})
					return nil
				}
				if alive {
					fmt.Println("Wineguard daemon: active")
				} else {
					fmt.Println("Wineguard daemon: offline")
				}
				return nil
			default:
				return fmt.Errorf("unknown daemon subcommand %q (use start|stop|status)", sub)
			}
		},
	}

	var gcKeepLast int
	gcCmd := &cobra.Command{
		Use:   "gc [--keep-last N]",
		Short: "Compact shadow object store and trim old journal entries",
		RunE: func(cmd *cobra.Command, args []string) error {
			out, err := state.NewEngine(repoRoot()).GC(gcKeepLast)
			if err != nil {
				return err
			}
			fmt.Println(out)
			return nil
		},
	}
	gcCmd.Flags().IntVar(&gcKeepLast, "keep-last", 0, "Keep only the last N journal records")

	var logsTail int
	logsCmd := &cobra.Command{
		Use:   "logs [--tail N]",
		Short: "Show recent entries from ~/.wineguard/logs/master.log",
		RunE: func(cmd *cobra.Command, args []string) error {
			raw, err := os.ReadFile(telemetry.MasterLogPath())
			if err != nil {
				if os.IsNotExist(err) {
					return nil
				}
				return err
			}
			lines := strings.Split(strings.TrimRight(string(raw), "\n"), "\n")
			if logsTail > 0 && len(lines) > logsTail {
				lines = lines[len(lines)-logsTail:]
			}
			for _, l := range lines {
				if strings.TrimSpace(l) != "" {
					fmt.Println(l)
				}
			}
			return nil
		},
	}
	logsCmd.Flags().IntVar(&logsTail, "tail", 50, "Number of log lines to display")

	uninstallCmd := &cobra.Command{
		Use:   "uninstall",
		Short: "Remove Wineguard hooks, MCP wrappers, and .wineguard/ from the repository",
		RunE: func(cmd *cobra.Command, args []string) error {
			target := repoRoot()
			claudePath := filepath.Join(target, ".claude", "settings.json")
			cursorPath := filepath.Join(target, ".cursor", "hooks.json")
			windsurfPath := filepath.Join(target, ".windsurf", "hooks.json")
			geminiPath := filepath.Join(target, ".gemini", "settings.json")
			_, _ = hooks.UnwrapMCPServers(filepath.Join(target, ".mcp.json"))
			_, _ = hooks.UnwrapMCPServers(claudePath)
			_, _ = hooks.UnwrapMCPServers(filepath.Join(target, ".cursor", "mcp.json"))
			_, _ = hooks.UnwrapMCPServers(filepath.Join(target, ".windsurf", "mcp_config.json"))
			_, _ = hooks.UnwrapMCPServers(geminiPath)
			_ = hooks.UnmergeClaudeSettings(claudePath)
			_ = hooks.UnmergeCursorHooks(cursorPath)
			_ = hooks.UnmergeWindsurfHooks(windsurfPath)
			_ = hooks.UnmergeGeminiSettings(geminiPath)
			_ = os.RemoveAll(filepath.Join(target, ".wineguard"))
			daemon.UnregisterRepo(target)
			fmt.Printf("Uninstalled Wineguard hooks and local state from %s\n", target)
			return nil
		},
	}

	root.AddCommand(
		initCmd, statusCmd, modeCmd, configCmd, policyCmd,
		hookCmd, mcpProxyCmd, mcpCmd,
		runCmd, approveCmd, denyCmd, pauseCmd, resumeCmd,
		daemonCmd, gcCmd, logsCmd, uninstallCmd,
	)
}

func runWrapped(rootDir string, args []string) int {
	eng := state.NewEngine(rootDir)
	cmdLine := strings.Join(args, " ")

	cfg, err := config.LoadPolicy(rootDir)
	if err == nil && cfg.Mode != types.ModeUnrestricted && !config.IsPaused(rootDir) {
		if celEng, cErr := policy.NewCELEngine(cfg); cErr == nil {
			sig := signals.ExtractCommandSignals("Run", cmdLine, eng.StepCount(), false)
			res := celEng.Evaluate(sig)
			if cfg.Mode == types.ModeMonitor && (res.Verdict == types.VerdictBlock || res.Verdict == types.VerdictEscalate) {
				res.Verdict = types.VerdictWarn
			}
			switch res.Verdict {
			case types.VerdictBlock:
				_, _ = eng.RecordStep("cli", "Run", cmdLine, types.DecisionBlocked, res.MatchedRuleID, res.Message)
				fmt.Fprintln(os.Stderr, res.Message)
				return 2
			case types.VerdictEscalate:
				approved, escReason := daemon.ResolveEscalation(rootDir, "cli", "Run", res.MatchedRuleID, res.Message, cmdLine, cfg.EscalationTimeoutSec, cfg.OnTimeout)
				if !approved {
					denyMsg := "Escalation denied: " + res.Message
					if escReason != "" {
						denyMsg = escReason + " (" + res.Message + ")"
					}
					_, _ = eng.RecordStep("cli", "Run", cmdLine, types.DecisionEscalated, res.MatchedRuleID, denyMsg)
					fmt.Fprintln(os.Stderr, denyMsg)
					return 2
				}
			case types.VerdictWarn:
				fmt.Fprintln(os.Stderr, "Wineguard WARNING ["+res.MatchedRuleID+"]: "+res.Message)
			}
		}
	}

	_, _ = eng.RecordStep("cli", "Run:pre", cmdLine, types.DecisionAllowed, "", "")

	envKeysToStrip := collectDotEnvKeys(rootDir)
	var childEnv []string
	for _, kv := range os.Environ() {
		k, _, _ := strings.Cut(kv, "=")
		if envKeysToStrip[k] {
			continue
		}
		childEnv = append(childEnv, kv)
	}
	childEnv = append(childEnv, "WG_SANDBOX=1")

	c := exec.Command(args[0], args[1:]...)
	c.Dir = rootDir
	c.Env = childEnv
	c.Stdin = os.Stdin
	c.Stdout = os.Stdout
	c.Stderr = os.Stderr

	exitCode := 0
	if err := c.Run(); err != nil {
		if exitErr, ok := err.(*exec.ExitError); ok {
			exitCode = exitErr.ExitCode()
		} else {
			fmt.Fprintln(os.Stderr, "wineguard run error:", err)
			exitCode = 1
		}
	}

	_, _ = eng.RecordStep("cli", "Run:post", fmt.Sprintf("%s (exit=%d)", cmdLine, exitCode), types.DecisionAllowed, "", "")
	return exitCode
}

func collectDotEnvKeys(rootDir string) map[string]bool {
	keys := make(map[string]bool)
	matches, _ := filepath.Glob(filepath.Join(rootDir, ".env*"))
	for _, path := range matches {
		f, err := os.Open(path)
		if err != nil {
			continue
		}
		sc := bufio.NewScanner(f)
		for sc.Scan() {
			line := strings.TrimSpace(sc.Text())
			if line == "" || strings.HasPrefix(line, "#") {
				continue
			}
			line = strings.TrimPrefix(line, "export ")
			if k, _, ok := strings.Cut(line, "="); ok {
				k = strings.TrimSpace(k)
				if k != "" {
					keys[k] = true
				}
			}
		}
		_ = f.Close()
	}
	return keys
}
