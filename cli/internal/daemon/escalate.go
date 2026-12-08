package daemon

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"
)

// PendingEscalation represents an active confirm/ESCALATE guardrail prompt
// waiting on user approval (via native OS popup, Desktop App modal, or CLI approve/deny).
type PendingEscalation struct {
	ID         string `json:"id"`
	RepoRoot   string `json:"repo_root"`
	Agent      string `json:"agent"`
	Tool       string `json:"tool"`
	Target     string `json:"target"`
	RuleID     string `json:"rule_id"`
	Message    string `json:"message"`
	TimeoutSec int    `json:"timeout_sec"`
	CreatedAt  string `json:"created_at"`
	ExpiresAt  string `json:"expires_at"`
}

var escalateProcessMu sync.Mutex

// PendingEscalationPath returns ~/.wineguard/pending_escalation.json.
func PendingEscalationPath() string {
	return filepath.Join(filepath.Dir(SocketPath()), "pending_escalation.json")
}

func writePendingEscalation(pe PendingEscalation) {
	p := PendingEscalationPath()
	_ = os.MkdirAll(filepath.Dir(p), 0o700)
	b, err := json.MarshalIndent(pe, "", "  ")
	if err != nil {
		return
	}
	tmp := fmt.Sprintf("%s.tmp.%d", p, os.Getpid())
	if os.WriteFile(tmp, b, 0o600) == nil {
		_ = os.Rename(tmp, p)
	}
}

func clearPendingEscalation(id string) {
	p := PendingEscalationPath()
	raw, err := os.ReadFile(p)
	if err != nil {
		return
	}
	var cur PendingEscalation
	if json.Unmarshal(raw, &cur) == nil && cur.ID != "" && cur.ID != id {
		return
	}
	_ = os.Remove(p)
}

func acquireEscalateLock() func() {
	escalateProcessMu.Lock()
	lockPath := filepath.Join(filepath.Dir(SocketPath()), "escalate.lock")
	_ = os.MkdirAll(filepath.Dir(lockPath), 0o700)
	f, err := os.OpenFile(lockPath, os.O_CREATE|os.O_RDWR, 0o600)
	if err != nil {
		return func() { escalateProcessMu.Unlock() }
	}
	_ = syscall.Flock(int(f.Fd()), syscall.LOCK_EX)
	return func() {
		_ = syscall.Flock(int(f.Fd()), syscall.LOCK_UN)
		_ = f.Close()
		escalateProcessMu.Unlock()
	}
}

// ResolveEscalation holds the caller until approved or denied via OS dialog,
// Desktop App popup, or `wineguard approve` / `wineguard deny`, or until timeoutSec elapses.
func ResolveEscalation(repoRoot, agent, tool, ruleID, msg, detail string, timeoutSec int, onTimeout string) (bool, string) {
	if timeoutSec <= 0 {
		timeoutSec = 45
	}
	unlock := acquireEscalateLock()
	defer unlock()

	now := time.Now().UTC()
	id := fmt.Sprintf("%d-%d", now.UnixNano(), os.Getpid())
	pe := PendingEscalation{
		ID:         id,
		RepoRoot:   repoRoot,
		Agent:      agent,
		Tool:       tool,
		Target:     detail,
		RuleID:     ruleID,
		Message:    msg,
		TimeoutSec: timeoutSec,
		CreatedAt:  now.Format(time.RFC3339),
		ExpiresAt:  now.Add(time.Duration(timeoutSec) * time.Second).Format(time.RFC3339),
	}
	writePendingEscalation(pe)
	defer clearPendingEscalation(id)

	ctx, cancel := context.WithTimeout(context.Background(), time.Duration(timeoutSec)*time.Second)
	defer cancel()

	type escResult struct {
		approved bool
		reason   string
	}
	resCh := make(chan escResult, 2)

	// Channel 1: Native OS popup dialog (osascript / zenity / kdialog / PowerShell)
	if os.Getenv("WINEGUARD_NO_OS_PROMPT") != "1" {
		go func() {
			ok, decided := PromptOSApproval(ctx, ruleID, msg, detail)
			if decided {
				resCh <- escResult{approved: ok}
			}
		}()
	}

	// Channel 2: Local Desktop App & CLI approval (`wineguard approve` / `wineguard deny` via ~/.wineguard/escalate.sock)
	go func() {
		ok, decided := WaitLocalCLIEscalation(ctx)
		if decided {
			resCh <- escResult{approved: ok}
		}
	}()

	select {
	case r := <-resCh:
		cancel()
		return r.approved, r.reason
	case <-ctx.Done():
		if strings.EqualFold(onTimeout, "allow") || onTimeout == "allow_in_monitor" {
			return true, "confirmation timed out (on_timeout: allow)"
		}
		return false, "Approval timed out — skip this protected target and continue with remaining tasks"
	}
}
