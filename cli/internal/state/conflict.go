package state

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"wineguard/cli/pkg/types"
)

type ConflictEntry struct {
	Path       string `json:"path"`
	OursBlob   string `json:"ours_blob,omitempty"`
	TheirsBlob string `json:"theirs_blob,omitempty"`
	BaseBlob   string `json:"base_blob,omitempty"`
	Mode       uint32 `json:"mode"`
	IsBinary   bool   `json:"is_binary"`
}

type ConflictState struct {
	Operation string                   `json:"operation"` // "undo", "merge", "rewind"
	PreOpHash string                   `json:"pre_op_hash"`
	Branch    string                   `json:"branch"`
	Target    string                   `json:"target"`
	Timestamp string                   `json:"timestamp"`
	Conflicts map[string]ConflictEntry `json:"conflicts"`
}

func (e *Engine) conflictStatePath() string {
	return filepath.Join(e.RepoRoot, ".wineguard", "CONFLICT_STATE.json")
}

func (e *Engine) LoadConflictState() (*ConflictState, error) {
	raw, err := os.ReadFile(e.conflictStatePath())
	if err != nil {
		return nil, err
	}
	var cs ConflictState
	if err := json.Unmarshal(raw, &cs); err != nil {
		return nil, err
	}
	if cs.Conflicts == nil {
		cs.Conflicts = make(map[string]ConflictEntry)
	}
	return &cs, nil
}

func (e *Engine) saveConflictStateUnlocked(cs *ConflictState) error {
	if cs == nil || len(cs.Conflicts) == 0 {
		_ = os.Remove(e.conflictStatePath())
		return nil
	}
	raw, err := json.MarshalIndent(cs, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(e.conflictStatePath(), raw, 0o600)
}

func (e *Engine) clearConflictStateUnlocked() {
	_ = os.Remove(e.conflictStatePath())
}

// AbortConflict restores the workspace to the pre-operation snapshot and clears CONFLICT_STATE.json.
func (e *Engine) AbortConflict(expectedOp string) error {
	return e.withLock(func() error {
		cs, err := e.LoadConflictState()
		if err != nil {
			return fmt.Errorf("no %s in progress", expectedOp)
		}
		if expectedOp != "" && cs.Operation != expectedOp {
			return fmt.Errorf("active conflict is %q, not %q", cs.Operation, expectedOp)
		}
		if cs.PreOpHash != "" {
			tree, err := e.ReadCommitTree(cs.PreOpHash)
			if err != nil {
				return err
			}
			if err := e.restoreTreeUnlocked(tree, nil); err != nil {
				return err
			}
		}
		e.clearConflictStateUnlocked()
		return nil
	})
}

// ResolveConflict resolves a conflicted path using --ours or --theirs from CONFLICT_STATE.json.
func (e *Engine) ResolveConflict(relPath, side string) error {
	return e.withLock(func() error {
		cs, err := e.LoadConflictState()
		if err != nil {
			return fmt.Errorf("no merge/undo conflict in progress")
		}
		norm := filepath.ToSlash(strings.TrimPrefix(relPath, "./"))
		ent, ok := cs.Conflicts[norm]
		if !ok {
			return fmt.Errorf("file %q is not in conflict", norm)
		}

		var blobHash string
		switch strings.ToLower(side) {
		case "ours":
			blobHash = ent.OursBlob
		case "theirs":
			blobHash = ent.TheirsBlob
		default:
			return fmt.Errorf("invalid resolution side %q (use ours or theirs)", side)
		}

		full := filepath.Join(e.RepoRoot, filepath.FromSlash(norm))
		if blobHash == "" {
			_ = os.Remove(full)
		} else {
			data, err := e.ReadBlob(blobHash)
			if err != nil {
				return err
			}
			perm := os.FileMode(ent.Mode)
			if perm == 0 {
				perm = 0o644
			}
			if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
				return err
			}
			if err := os.WriteFile(full, data, perm); err != nil {
				return err
			}
			_ = os.Chmod(full, perm)
		}

		delete(cs.Conflicts, norm)
		raw, err := json.MarshalIndent(cs, "", "  ")
		if err != nil {
			return err
		}
		return os.WriteFile(e.conflictStatePath(), raw, 0o600)
	})
}

// ContinueConflict verifies all conflict markers are resolved and finalizes the pending operation.
func (e *Engine) ContinueConflict(expectedOp string) error {
	return e.withLock(func() error {
		cs, err := e.LoadConflictState()
		if err != nil {
			return fmt.Errorf("no %s in progress", expectedOp)
		}
		if expectedOp != "" && cs.Operation != expectedOp {
			return fmt.Errorf("active conflict is %q, not %q", cs.Operation, expectedOp)
		}
		for p, ent := range cs.Conflicts {
			if ent.IsBinary {
				return fmt.Errorf("unresolved binary conflict in %s (run `wineguard resolve %s --ours|--theirs`)", p, p)
			}
			full := filepath.Join(e.RepoRoot, filepath.FromSlash(p))
			raw, rErr := os.ReadFile(full)
			if rErr == nil {
				s := string(raw)
				if strings.Contains(s, "<<<<<<< ") && strings.Contains(s, "=======") && strings.Contains(s, ">>>>>>> ") {
					return fmt.Errorf("conflict markers remain in %s", p)
				}
			}
			delete(cs.Conflicts, p)
		}

		snapHash, err := e.snapshotUnlocked(fmt.Sprintf("%s %s (resolved)", cs.Operation, cs.Target))
		if err != nil {
			return err
		}
		_ = e.appendReflogUnlocked(cs.Operation, cs.PreOpHash, string(snapHash), cs.Target)
		records, _ := e.readJournalUnlocked()
		var nextID types.StepID = 1
		if len(records) > 0 {
			nextID = records[len(records)-1].StepID + 1
		}
		_ = e.appendJournalUnlocked(types.StepRecord{
			StepID:       nextID,
			Timestamp:    time.Now().UTC().Format(time.RFC3339),
			SnapshotHash: snapHash,
			Branch:       e.currentBranchUnlocked(),
			Agent:        "cli",
			Tool:         strings.Title(cs.Operation) + "Continue",
			Target:       cs.Target,
			Decision:     types.DecisionAllowed,
		})
		e.clearConflictStateUnlocked()
		return nil
	})
}
