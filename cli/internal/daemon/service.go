package daemon

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"
)

func OpenBrowser(targetURL string) {
	var cmd *exec.Cmd
	switch runtime.GOOS {
	case "darwin":
		cmd = exec.Command("open", targetURL)
	case "windows":
		cmd = exec.Command("cmd", "/c", "start", targetURL)
	default:
		cmd = exec.Command("xdg-open", targetURL)
	}
	_ = cmd.Start()
}

func InstallAndStartService(mwURL, portalURL string) error {
	exe, err := os.Executable()
	if err != nil {
		exe = "wineguard"
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return err
	}
	wgHome := filepath.Join(home, ".wineguard")
	logDir := filepath.Join(wgHome, "logs")
	_ = os.MkdirAll(logDir, 0o755)

	_ = mwURL
	_ = portalURL

	switch runtime.GOOS {
	case "darwin":
		plistDir := filepath.Join(home, "Library", "LaunchAgents")
		_ = os.MkdirAll(plistDir, 0o755)
		plistPath := filepath.Join(plistDir, "dev.bluewine.wineguard.plist")
		plist := fmt.Sprintf(`<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>dev.bluewine.wineguard</string>
  <key>ProgramArguments</key>
  <array>
    <string>%s</string>
    <string>daemon</string>
  </array>
  <key>WorkingDirectory</key><string>%s</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>WINEGUARD_MIDDLEWARE_URL</key><string>%s</string>
    <key>WINEGUARD_PORTAL_URL</key><string>%s</string>
  </dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>%s/daemon.out.log</string>
  <key>StandardErrorPath</key><string>%s/daemon.err.log</string>
</dict>
</plist>
`, exe, wgHome, mwURL, portalURL, logDir, logDir)
		if err := os.WriteFile(plistPath, []byte(plist), 0o644); err != nil {
			return err
		}
		_ = exec.Command("launchctl", "unload", plistPath).Run()
		return exec.Command("launchctl", "load", plistPath).Run()

	case "linux":
		unitDir := filepath.Join(home, ".config", "systemd", "user")
		_ = os.MkdirAll(unitDir, 0o755)
		unitPath := filepath.Join(unitDir, "wineguard.service")
		unit := fmt.Sprintf(`[Unit]
Description=Wineguard Fleet Daemon
After=network-online.target

[Service]
ExecStart=%s daemon
WorkingDirectory=%s
Environment=WINEGUARD_MIDDLEWARE_URL=%s
Environment=WINEGUARD_PORTAL_URL=%s
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
`, exe, wgHome, mwURL, portalURL)
		if err := os.WriteFile(unitPath, []byte(unit), 0o644); err != nil {
			return err
		}
		_ = exec.Command("systemctl", "--user", "daemon-reload").Run()
		return exec.Command("systemctl", "--user", "enable", "--now", "wineguard.service").Run()

	default:
		cmd := exec.Command(exe, "daemon")
		cmd.Dir = wgHome
		cmd.Env = append(os.Environ(),
			"WINEGUARD_MIDDLEWARE_URL="+mwURL,
			"WINEGUARD_PORTAL_URL="+portalURL,
		)
		return cmd.Start()
	}
}

func StopAndUninstallService() {
	home, err := os.UserHomeDir()
	if err != nil {
		return
	}
	switch runtime.GOOS {
	case "darwin":
		plistPath := filepath.Join(home, "Library", "LaunchAgents", "dev.bluewine.wineguard.plist")
		_ = exec.Command("launchctl", "unload", plistPath).Run()
		_ = os.Remove(plistPath)
	case "linux":
		unitPath := filepath.Join(home, ".config", "systemd", "user", "wineguard.service")
		_ = exec.Command("systemctl", "--user", "disable", "--now", "wineguard.service").Run()
		_ = os.Remove(unitPath)
	}
}

func EnsureDaemonRunning() {
	if IsDaemonRunning() {
		return
	}
	exe, err := os.Executable()
	if err == nil && strings.HasSuffix(filepath.Base(exe), ".test") {
		return
	}
	_ = InstallAndStartService("", "")
	deadline := time.Now().Add(1500 * time.Millisecond)
	for time.Now().Before(deadline) {
		if IsDaemonRunning() {
			return
		}
		time.Sleep(50 * time.Millisecond)
	}
	// Fallback: launch detached daemon directly if launchd/systemd didn't bind socket in time
	if err == nil {
		cmd := exec.Command(exe, "daemon")
		home, _ := os.UserHomeDir()
		if home != "" {
			cmd.Dir = filepath.Join(home, ".wineguard")
			_ = os.MkdirAll(cmd.Dir, 0o755)
		}
		_ = cmd.Start()
		deadline2 := time.Now().Add(1 * time.Second)
		for time.Now().Before(deadline2) {
			if IsDaemonRunning() {
				return
			}
			time.Sleep(50 * time.Millisecond)
		}
	}
}
