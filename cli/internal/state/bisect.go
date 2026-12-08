package state

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"

	"wineguard/cli/pkg/types"
)

type BisectState struct {
	Active         bool           `json:"active"`
	OriginalBranch string         `json:"original_branch"`
	OriginalHead   string         `json:"original_head"`
	GoodStepID     types.StepID   `json:"good_step_id,omitempty"`
	BadStepID      types.StepID   `json:"bad_step_id,omitempty"`
	Candidates     []types.StepID `json:"candidates,omitempty"`
	LowIdx         int            `json:"low_idx"`
	HighIdx        int            `json:"high_idx"`
	CurrentIdx     int            `json:"current_idx"`
	FirstBad       types.StepID   `json:"first_bad,omitempty"`
}

func (e *Engine) bisectPath() string {
	return filepath.Join(e.RepoRoot, ".wineguard", "BISECT_STATE.json")
}

func (e *Engine) LoadBisectState() (*BisectState, error) {
	raw, err := os.ReadFile(e.bisectPath())
	if err != nil {
		return nil, err
	}
	var bs BisectState
	if err := json.Unmarshal(raw, &bs); err != nil {
		return nil, err
	}
	return &bs, nil
}

func (e *Engine) saveBisectStateUnlocked(bs *BisectState) error {
	raw, err := json.MarshalIndent(bs, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(e.bisectPath(), raw, 0o600)
}

func (e *Engine) BisectStart() error {
	return e.withLock(func() error {
		br, head := e.readHeadRefUnlocked()
		if head == "" {
			return fmt.Errorf("no commits found; cannot start bisect")
		}
		bs := &BisectState{
			Active:         true,
			OriginalBranch: br,
			OriginalHead:   head,
		}
		return e.saveBisectStateUnlocked(bs)
	})
}

func (e *Engine) BisectMark(kind, rev string) (string, error) {
	if rev == "" {
		rev = "HEAD"
	}
	resolved, err := e.ResolveRev(rev)
	if err != nil {
		return "", err
	}

	var msg string
	err = e.withLock(func() error {
		bs, err := e.LoadBisectState()
		if err != nil {
			br, head := e.readHeadRefUnlocked()
			bs = &BisectState{
				Active:         true,
				OriginalBranch: br,
				OriginalHead:   head,
			}
		}

		switch kind {
		case "good":
			bs.GoodStepID = resolved.StepID
		case "bad":
			bs.BadStepID = resolved.StepID
		default:
			return fmt.Errorf("unknown bisect mark %q", kind)
		}

		if bs.GoodStepID == 0 || bs.BadStepID == 0 {
			if err := e.saveBisectStateUnlocked(bs); err != nil {
				return err
			}
			msg = fmt.Sprintf("Marked step %d as %s. Waiting for %s step.", resolved.StepID, kind, map[string]string{"good": "bad", "bad": "good"}[kind])
			return nil
		}

		if len(bs.Candidates) == 0 {
			records, err := e.readJournalUnlocked()
			if err != nil {
				return err
			}
			for _, r := range records {
				if r.SnapshotHash == "" {
					continue
				}
				if r.StepID >= bs.GoodStepID && r.StepID <= bs.BadStepID {
					bs.Candidates = append(bs.Candidates, r.StepID)
				}
			}
			if len(bs.Candidates) < 2 {
				return fmt.Errorf("need at least 2 snapshot steps between %d and %d", bs.GoodStepID, bs.BadStepID)
			}
			bs.LowIdx = 0
			bs.HighIdx = len(bs.Candidates) - 1
		} else {
			if kind == "good" {
				bs.LowIdx = bs.CurrentIdx
			} else {
				bs.HighIdx = bs.CurrentIdx
			}
		}

		if bs.HighIdx-bs.LowIdx <= 1 {
			bs.FirstBad = bs.Candidates[bs.HighIdx]
			_ = e.saveBisectStateUnlocked(bs)
			msg = fmt.Sprintf("Step %d is the first bad step", bs.FirstBad)
			return nil
		}

		mid := (bs.LowIdx + bs.HighIdx) / 2
		bs.CurrentIdx = mid
		midStep := bs.Candidates[mid]
		if err := e.checkoutStepSnapshotUnlocked(midStep); err != nil {
			return err
		}
		if err := e.saveBisectStateUnlocked(bs); err != nil {
			return err
		}
		remaining := bs.HighIdx - bs.LowIdx - 1
		msg = fmt.Sprintf("Bisecting: %d step(s) left to test (testing step %d)", remaining, midStep)
		return nil
	})
	return msg, err
}

func (e *Engine) checkoutStepSnapshotUnlocked(stepID types.StepID) error {
	records, err := e.readJournalUnlocked()
	if err != nil {
		return err
	}
	for _, r := range records {
		if r.StepID == stepID && r.SnapshotHash != "" {
			tree, err := e.ReadCommitTree(string(r.SnapshotHash))
			if err != nil {
				return err
			}
			return e.restoreTreeUnlocked(tree, nil)
		}
	}
	return fmt.Errorf("snapshot for step %d not found", stepID)
}

func (e *Engine) BisectRun(cmdArgs []string) (string, error) {
	if len(cmdArgs) == 0 {
		return "", fmt.Errorf("command required for `wineguard bisect run <cmd>`")
	}
	for {
		bs, err := e.LoadBisectState()
		if err != nil || !bs.Active {
			return "", fmt.Errorf("no active bisect session (run `wineguard bisect start`, `good`, and `bad` first)")
		}
		if bs.FirstBad != 0 {
			return fmt.Sprintf("Step %d is the first bad step", bs.FirstBad), nil
		}
		if len(bs.Candidates) == 0 {
			return "", fmt.Errorf("mark both good and bad steps before running `bisect run`")
		}
		curStep := bs.Candidates[bs.CurrentIdx]
		var c *exec.Cmd
		if len(cmdArgs) == 1 && strings.ContainsAny(cmdArgs[0], " \t'\"|&;<>") {
			if runtime.GOOS == "windows" {
				c = exec.Command("cmd", "/C", cmdArgs[0])
			} else {
				c = exec.Command("sh", "-c", cmdArgs[0])
			}
		} else {
			c = exec.Command(cmdArgs[0], cmdArgs[1:]...)
		}
		c.Dir = e.RepoRoot
		out, runErr := c.CombinedOutput()
		_ = out
		mark := "good"
		if runErr != nil {
			if exitErr, ok := runErr.(*exec.ExitError); ok && exitErr.ExitCode() == 125 {
				return "", fmt.Errorf("command exited 125 (skip) at step %d", curStep)
			}
			mark = "bad"
		}
		msg, mErr := e.BisectMark(mark, fmt.Sprintf("%d", curStep))
		if mErr != nil {
			return "", mErr
		}
		if strings.Contains(msg, "is the first bad step") {
			return msg, nil
		}
	}
}

func (e *Engine) BisectReset() error {
	return e.withLock(func() error {
		bs, err := e.LoadBisectState()
		if err != nil {
			return fmt.Errorf("no bisect in progress")
		}
		if bs.OriginalHead != "" {
			tree, err := e.ReadCommitTree(bs.OriginalHead)
			if err == nil {
				_ = e.restoreTreeUnlocked(tree, nil)
			}
		}
		_ = os.Remove(e.bisectPath())
		return nil
	})
}
