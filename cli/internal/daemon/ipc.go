package daemon

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strings"
	"time"

	"wineguard/cli/internal/telemetry"
	"wineguard/cli/pkg/types"
)

type IPCMessage struct {
	Type string            `json:"type"` // "step_event"
	Repo string            `json:"repo"`
	Step *types.StepRecord `json:"step,omitempty"`
}

func SocketPath() string {
	home, err := os.UserHomeDir()
	if err != nil {
		return filepath.Join(os.TempDir(), ".wineguard", "daemon.sock")
	}
	return filepath.Join(home, ".wineguard", "daemon.sock")
}

func EscalateSocketPath() string {
	home, err := os.UserHomeDir()
	if err != nil {
		return filepath.Join(os.TempDir(), ".wineguard", "escalate.sock")
	}
	return filepath.Join(home, ".wineguard", "escalate.sock")
}

func IsDaemonRunning() bool {
	conn, err := net.DialTimeout("unix", SocketPath(), 5*time.Millisecond)
	if err != nil {
		return false
	}
	_ = conn.Close()
	return true
}

// EmitStepAsync sends a StepRecord to the local daemon socket with a strict <5ms timeout.
func EmitStepAsync(repoRoot string, rec types.StepRecord) {
	sock := SocketPath()
	go func() {
		defer telemetry.RecoverAndReport("ipc-client")
		conn, err := net.DialTimeout("unix", sock, 5*time.Millisecond)
		if err != nil {
			return
		}
		defer conn.Close()
		_ = conn.SetWriteDeadline(time.Now().Add(5 * time.Millisecond))
		msg := IPCMessage{
			Type: "step_event",
			Repo: repoRoot,
			Step: &rec,
		}
		b, err := json.Marshal(msg)
		if err != nil {
			return
		}
		_, _ = conn.Write(append(b, '\n'))
	}()
}

// EscalationDecisionPath returns ~/.wineguard/escalation_decision.json.
func EscalationDecisionPath() string {
	home, err := os.UserHomeDir()
	if err != nil {
		return filepath.Join(os.TempDir(), ".wineguard", "escalation_decision.json")
	}
	return filepath.Join(home, ".wineguard", "escalation_decision.json")
}

// WaitLocalCLIEscalation opens ~/.wineguard/escalate.sock and waits for `wineguard approve` or `wineguard deny`
// (also polling ~/.wineguard/escalation_decision.json as a portable fallback).
func WaitLocalCLIEscalation(ctx context.Context) (bool, bool) {
	decFile := EscalationDecisionPath()
	_ = os.Remove(decFile)

	sock := EscalateSocketPath()
	_ = os.MkdirAll(filepath.Dir(sock), 0o700)
	_ = os.Remove(sock)
	ln, err := net.Listen("unix", sock)
	if err == nil {
		_ = os.Chmod(sock, 0o600)
		defer func() {
			_ = ln.Close()
			_ = os.Remove(sock)
		}()
		go func() {
			<-ctx.Done()
			_ = ln.Close()
		}()
	}

	fileCh := make(chan bool, 1)
	go func() {
		ticker := time.NewTicker(50 * time.Millisecond)
		defer ticker.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				raw, rErr := os.ReadFile(decFile)
				if rErr != nil {
					continue
				}
				var p struct {
					Approved bool `json:"approved"`
				}
				if json.Unmarshal(raw, &p) == nil {
					_ = os.Remove(decFile)
					select {
					case fileCh <- p.Approved:
					default:
					}
					return
				}
			}
		}
	}()

	if ln == nil {
		select {
		case approved := <-fileCh:
			return approved, true
		case <-ctx.Done():
			return false, false
		}
	}

	sockCh := make(chan bool, 1)
	go func() {
		for {
			conn, aErr := ln.Accept()
			if aErr != nil {
				return
			}
			sc := bufio.NewScanner(conn)
			if sc.Scan() {
				dec := strings.ToLower(strings.TrimSpace(sc.Text()))
				_, _ = conn.Write([]byte("ok\n"))
				_ = conn.Close()
				if dec == "approve" {
					sockCh <- true
					return
				}
				if dec == "deny" {
					sockCh <- false
					return
				}
			} else {
				_ = conn.Close()
			}
		}
	}()

	select {
	case approved := <-sockCh:
		return approved, true
	case approved := <-fileCh:
		return approved, true
	case <-ctx.Done():
		return false, false
	}
}

// SendLocalEscalationDecision is called by `wineguard approve` or `wineguard deny`.
func SendLocalEscalationDecision(approved bool) error {
	conn, err := net.DialTimeout("unix", EscalateSocketPath(), 500*time.Millisecond)
	if err == nil {
		defer conn.Close()
		cmd := "deny\n"
		if approved {
			cmd = "approve\n"
		}
		_, err = conn.Write([]byte(cmd))
		return err
	}
	if _, statErr := os.Stat(PendingEscalationPath()); statErr == nil {
		b, _ := json.Marshal(map[string]interface{}{"approved": approved})
		return os.WriteFile(EscalationDecisionPath(), b, 0o600)
	}
	return fmt.Errorf("no pending local escalation found")
}

// StartIPCServer starts the local Unix socket server at ~/.wineguard/daemon.sock.
func StartIPCServer(stepCh chan<- IPCMessage) (net.Listener, error) {
	sock := SocketPath()
	_ = os.MkdirAll(filepath.Dir(sock), 0o700)
	_ = os.Remove(sock)
	ln, err := net.Listen("unix", sock)
	if err != nil {
		return nil, err
	}
	_ = os.Chmod(sock, 0o600)

	go func() {
		defer telemetry.RecoverAndReport("ipc-server")
		for {
			conn, err := ln.Accept()
			if err != nil {
				return
			}
			go func(c net.Conn) {
				defer telemetry.RecoverAndReport("ipc-conn")
				defer c.Close()
				scanner := bufio.NewScanner(c)
				scanner.Buffer(make([]byte, 0, 64*1024), 2*1024*1024)
				if !scanner.Scan() {
					return
				}
				var msg IPCMessage
				if json.Unmarshal(scanner.Bytes(), &msg) == nil && msg.Type == "step_event" {
					select {
					case stepCh <- msg:
					default:
					}
				}
			}(conn)
		}
	}()
	return ln, nil
}

// RunDaemon starts the Unix IPC server and repo watcher until stopCh closes.
func RunDaemon(stopCh <-chan struct{}) error {
	go StartRepoWatcher(stopCh)

	stepCh := make(chan IPCMessage, 256)
	ln, err := StartIPCServer(stepCh)
	if err != nil {
		return err
	}
	defer func() {
		_ = ln.Close()
		_ = os.Remove(SocketPath())
	}()

	telemetry.Info("daemon", "Wineguard daemon listening", map[string]interface{}{
		"socket": SocketPath(),
	})

	for {
		select {
		case <-stopCh:
			return nil
		case msg := <-stepCh:
			if msg.Step != nil {
				telemetry.Info("daemon", "Step event received", map[string]interface{}{
					"repo":    msg.Repo,
					"step_id": msg.Step.StepID,
					"tool":    msg.Step.Tool,
				})
			}
		}
	}
}
