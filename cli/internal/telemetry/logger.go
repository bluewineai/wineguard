package telemetry

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"runtime/debug"
	"strings"
	"sync"
	"time"
)

const (
	maxLogSizeBytes = 10 * 1024 * 1024 // 10 MB
	maxLogArchives  = 5
	CLIVersion      = "2.0.0"
)

type LogEntry struct {
	Timestamp string                 `json:"timestamp"`
	Level     string                 `json:"level"`
	Component string                 `json:"component"`
	SessionID string                 `json:"session_id,omitempty"`
	Message   string                 `json:"message"`
	Fields    map[string]interface{} `json:"fields,omitempty"`
}

type CrashBundle struct {
	Timestamp     string   `json:"timestamp"`
	CLIVersion    string   `json:"cli_version"`
	OSArch        string   `json:"os_arch"`
	Component     string   `json:"component"`
	ErrorHash     string   `json:"error_hash"`
	ScrubbedStack []string `json:"scrubbed_stack"`
}

var (
	logMu       sync.Mutex
	sessionOnce sync.Once
	sessionID   string
	rePathScrub = regexp.MustCompile(`(/Users/[^\s:/]+|/home/[^\s:/]+|[A-Za-z]:\\Users\\[^\s:\\]+)`)
)

func getSessionID() string {
	sessionOnce.Do(func() {
		sessionID = fmt.Sprintf("sess-%d", time.Now().UnixNano())
	})
	return sessionID
}

func homeWineguardDir() string {
	home, err := os.UserHomeDir()
	if err != nil {
		return filepath.Join(os.TempDir(), ".wineguard")
	}
	return filepath.Join(home, ".wineguard")
}

func MasterLogPath() string {
	return filepath.Join(homeWineguardDir(), "logs", "master.log")
}

func rotateIfNeeded(logPath string) {
	info, err := os.Stat(logPath)
	if err != nil || info.Size() < maxLogSizeBytes {
		return
	}
	for i := maxLogArchives - 1; i >= 1; i-- {
		src := fmt.Sprintf("%s.%d", logPath, i)
		dst := fmt.Sprintf("%s.%d", logPath, i+1)
		_ = os.Rename(src, dst)
	}
	_ = os.Rename(logPath, logPath+".1")
}

func Log(level, component, message string, fields map[string]interface{}) {
	logMu.Lock()
	defer logMu.Unlock()

	logPath := MasterLogPath()
	_ = os.MkdirAll(filepath.Dir(logPath), 0o755)
	rotateIfNeeded(logPath)

	entry := LogEntry{
		Timestamp: time.Now().UTC().Format(time.RFC3339Nano),
		Level:     strings.ToUpper(level),
		Component: component,
		SessionID: getSessionID(),
		Message:   message,
		Fields:    fields,
	}
	b, err := json.Marshal(entry)
	if err != nil {
		return
	}
	f, err := os.OpenFile(logPath, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err != nil {
		return
	}
	defer f.Close()
	_, _ = f.Write(append(b, '\n'))
}

func Info(component, message string, fields ...map[string]interface{}) {
	var f map[string]interface{}
	if len(fields) > 0 {
		f = fields[0]
	}
	Log("INFO", component, message, f)
}

func Warn(component, message string, fields ...map[string]interface{}) {
	var f map[string]interface{}
	if len(fields) > 0 {
		f = fields[0]
	}
	Log("WARN", component, message, f)
}

func Error(component, message string, fields ...map[string]interface{}) {
	var f map[string]interface{}
	if len(fields) > 0 {
		f = fields[0]
	}
	Log("ERROR", component, message, f)
}

func ScrubStack(rawStack string) []string {
	scrubbed := rePathScrub.ReplaceAllString(rawStack, "<HOME>")
	if user := os.Getenv("USER"); user != "" && len(user) > 2 {
		scrubbed = strings.ReplaceAll(scrubbed, user, "<USER>")
	}
	lines := strings.Split(strings.TrimSpace(scrubbed), "\n")
	if len(lines) > 24 {
		lines = lines[:24]
	}
	return lines
}

func RecordCrash(component string, errVal interface{}, rawStack string) string {
	errStr := fmt.Sprintf("%v", errVal)
	sum := sha256.Sum256([]byte(component + ":" + errStr))
	bundle := CrashBundle{
		Timestamp:     time.Now().UTC().Format(time.RFC3339),
		CLIVersion:    CLIVersion,
		OSArch:        runtime.GOOS + "/" + runtime.GOARCH,
		Component:     component,
		ErrorHash:     hex.EncodeToString(sum[:8]),
		ScrubbedStack: ScrubStack(rawStack),
	}

	crashDir := filepath.Join(homeWineguardDir(), "crashes")
	_ = os.MkdirAll(crashDir, 0o755)
	crashFile := filepath.Join(crashDir, fmt.Sprintf("crash-%d.json", time.Now().UTC().UnixNano()))
	b, _ := json.MarshalIndent(bundle, "", "  ")
	_ = os.WriteFile(crashFile, b, 0o600)

	Error(component, "Unhandled panic/crash captured", map[string]interface{}{
		"error_hash": bundle.ErrorHash,
		"crash_file": filepath.Base(crashFile),
	})

	// Best-effort async post with strict 200ms timeout
	if mw := strings.TrimSpace(os.Getenv("WINEGUARD_MIDDLEWARE_URL")); mw != "" {
		done := make(chan struct{})
		go func() {
			defer close(done)
			client := &http.Client{Timeout: 180 * time.Millisecond}
			req, reqErr := http.NewRequest(http.MethodPost, strings.TrimRight(mw, "/")+"/v1/telemetry/crash", bytes.NewReader(b))
			if reqErr == nil {
				req.Header.Set("Content-Type", "application/json")
				resp, respErr := client.Do(req)
				if respErr == nil {
					_ = resp.Body.Close()
				}
			}
		}()
		select {
		case <-done:
		case <-time.After(200 * time.Millisecond):
		}
	}
	return crashFile
}

func RecoverAndReport(component string) {
	if r := recover(); r != nil {
		RecordCrash(component, r, string(debug.Stack()))
		fmt.Fprintf(os.Stderr, "Wineguard internal error in %s (anonymized crash report saved to ~/.wineguard/crashes/).\n", component)
		os.Exit(1)
	}
}
