package state

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"wineguard/cli/internal/ui"
	"wineguard/cli/internal/vault"
	"wineguard/cli/pkg/types"
)

type ReflogEntry struct {
	Timestamp string `json:"timestamp"`
	Action    string `json:"action"`
	FromHash  string `json:"from_hash"`
	ToHash    string `json:"to_hash"`
	Detail    string `json:"detail"`
}

func (e *Engine) reflogFile() string {
	return filepath.Join(e.RepoRoot, ".wineguard", "reflog.vault")
}

func (e *Engine) origHeadFile() string {
	return filepath.Join(e.RepoRoot, ".wineguard", "ORIG_HEAD")
}

func (e *Engine) writeOrigHeadUnlocked(commitHash string) {
	if commitHash == "" {
		return
	}
	_ = os.WriteFile(e.origHeadFile(), []byte(strings.TrimSpace(commitHash)+"\n"), 0o644)
}

func (e *Engine) readOrigHeadUnlocked() string {
	data, err := os.ReadFile(e.origHeadFile())
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(data))
}

func (e *Engine) readReflogUnlocked() []ReflogEntry {
	data, err := vault.ReadEncryptedFile(e.reflogFile(), "reflog")
	if err != nil {
		return nil
	}
	var out []ReflogEntry
	_ = json.Unmarshal(data, &out)
	return out
}

func (e *Engine) appendReflogUnlocked(action, fromHash, toHash, detail string) error {
	entries := e.readReflogUnlocked()
	entries = append(entries, ReflogEntry{
		Timestamp: time.Now().UTC().Format(time.RFC3339),
		Action:    action,
		FromHash:  fromHash,
		ToHash:    toHash,
		Detail:    detail,
	})
	if len(entries) > 200 {
		entries = entries[len(entries)-200:]
	}
	b, _ := json.Marshal(entries)
	return vault.WriteEncryptedFile(e.reflogFile(), "reflog", b, 0o600)
}

func (e *Engine) Reflog() (string, error) {
	var out string
	err := e.withLock(func() error {
		entries := e.readReflogUnlocked()
		if len(entries) == 0 {
			out = "(reflog is empty)"
			return nil
		}
		var b strings.Builder
		for i := len(entries) - 1; i >= 0; i-- {
			idx := len(entries) - 1 - i
			en := entries[i]
			h := en.ToHash
			if len(h) > 10 {
				h = h[:10]
			}
			fmt.Fprintf(&b, "%-10s HEAD@{%d}: %-10s %s\n", h, idx, en.Action, en.Detail)
		}
		out = strings.TrimRight(b.String(), "\n")
		return nil
	})
	return out, err
}

func (e *Engine) ResolveRev(rev string) (*types.StepRecord, error) {
	records, err := e.ReadJournal()
	if err != nil {
		return nil, err
	}
	if len(records) == 0 {
		return nil, fmt.Errorf("no steps in journal")
	}

	r := strings.TrimSpace(rev)
	if strings.HasPrefix(r, "HEAD@{") && strings.HasSuffix(r, "}") {
		nStr := strings.TrimSuffix(strings.TrimPrefix(r, "HEAD@{"), "}")
		n, err := strconv.Atoi(nStr)
		if err != nil || n < 0 {
			return nil, fmt.Errorf("invalid reflog revision %q", rev)
		}
		entries := e.readReflogUnlocked()
		idx := len(entries) - 1 - n
		if idx < 0 || idx >= len(entries) {
			return nil, fmt.Errorf("reflog %q out of range", rev)
		}
		targetHash := entries[idx].ToHash
		if len(targetHash) > 12 {
			targetHash = targetHash[:12]
		}
		for i := len(records) - 1; i >= 0; i-- {
			if string(records[i].SnapshotHash) == targetHash {
				rec := records[i]
				return &rec, nil
			}
		}
		return &types.StepRecord{SnapshotHash: types.SnapshotHash(targetHash)}, nil
	}

	if r == "ORIG_HEAD" || strings.HasPrefix(r, "ORIG_HEAD~") {
		origHash := e.readOrigHeadUnlocked()
		if origHash == "" {
			return nil, fmt.Errorf("ORIG_HEAD not set")
		}
		n := 0
		if strings.HasPrefix(r, "ORIG_HEAD~") {
			parsed, err := strconv.Atoi(strings.TrimPrefix(r, "ORIG_HEAD~"))
			if err != nil || parsed < 0 {
				return nil, fmt.Errorf("invalid revision %q", rev)
			}
			n = parsed
		}
		short := origHash
		if len(short) > 12 {
			short = short[:12]
		}
		for i := len(records) - 1; i >= 0; i-- {
			if string(records[i].SnapshotHash) == short || strings.HasPrefix(origHash, string(records[i].SnapshotHash)) {
				idx := i - n
				if idx < 0 {
					return nil, fmt.Errorf("revision %q out of range", rev)
				}
				rec := records[idx]
				return &rec, nil
			}
		}
		if n == 0 {
			return &types.StepRecord{SnapshotHash: types.SnapshotHash(short)}, nil
		}
		return nil, fmt.Errorf("ORIG_HEAD~%d could not be resolved in journal", n)
	}

	if r == "" || r == "HEAD" {
		rec := records[len(records)-1]
		return &rec, nil
	}
	if strings.HasPrefix(r, "HEAD~") {
		nStr := strings.TrimPrefix(r, "HEAD~")
		n, err := strconv.Atoi(nStr)
		if err != nil || n < 0 {
			return nil, fmt.Errorf("invalid revision %q", rev)
		}
		idx := len(records) - 1 - n
		if idx < 0 {
			return nil, fmt.Errorf("revision %q out of range", rev)
		}
		rec := records[idx]
		return &rec, nil
	}

	r = strings.TrimPrefix(r, "step:")
	r = strings.TrimPrefix(r, "@step-")
	if id, err := strconv.ParseUint(r, 10, 64); err == nil {
		for i := range records {
			if records[i].StepID == types.StepID(id) {
				rec := records[i]
				return &rec, nil
			}
		}
		return nil, fmt.Errorf("step %d not found", id)
	}

	// Branch or tag ref
	for _, refPath := range []string{
		filepath.Join(e.refsHeadsDir(), rev),
		filepath.Join(e.refsTagsDir(), rev),
	} {
		if data, err := os.ReadFile(refPath); err == nil {
			h := strings.TrimSpace(string(data))
			if len(h) > 12 {
				h = h[:12]
			}
			for i := len(records) - 1; i >= 0; i-- {
				if string(records[i].SnapshotHash) == h {
					rec := records[i]
					return &rec, nil
				}
			}
			return &types.StepRecord{SnapshotHash: types.SnapshotHash(h)}, nil
		}
	}

	// Commit hash prefix match
	for i := len(records) - 1; i >= 0; i-- {
		if records[i].SnapshotHash != "" && strings.HasPrefix(string(records[i].SnapshotHash), rev) {
			rec := records[i]
			return &rec, nil
		}
	}

	return nil, fmt.Errorf("unknown revision %q", rev)
}

func (e *Engine) DiffRange(revSpec string, pathspecs []string) (string, error) {
	if strings.Contains(revSpec, "..") {
		parts := strings.SplitN(revSpec, "..", 2)
		r1, err := e.ResolveRev(parts[0])
		if err != nil {
			return "", err
		}
		r2, err := e.ResolveRev(parts[1])
		if err != nil {
			return "", err
		}
		t1, err := e.ReadCommitTree(string(r1.SnapshotHash))
		if err != nil {
			return "", err
		}
		t2, err := e.ReadCommitTree(string(r2.SnapshotHash))
		if err != nil {
			return "", err
		}
		return ui.FormatDiff(e.diffTrees(t1, t2, pathspecs)), nil
	}

	target, err := e.ResolveRev(revSpec)
	if err != nil {
		return "", err
	}
	records, _ := e.ReadJournal()
	var prevHash types.SnapshotHash
	for _, r := range records {
		if r.StepID == target.StepID {
			break
		}
		if r.SnapshotHash != "" && (r.Decision == types.DecisionAllowed || r.Decision == types.DecisionWarned) {
			prevHash = r.SnapshotHash
		}
	}

	tOld := &TreeObject{Entries: make(map[string]TreeEntry)}
	if prevHash != "" {
		if t, err := e.ReadCommitTree(string(prevHash)); err == nil {
			tOld = t
		}
	}
	tNew, err := e.ReadCommitTree(string(target.SnapshotHash))
	if err != nil {
		return "", err
	}
	return ui.FormatDiff(e.diffTrees(tOld, tNew, pathspecs)), nil
}

func (e *Engine) ShowStep(rev string, pathspecs []string) (string, error) {
	rec, err := e.ResolveRev(rev)
	if err != nil {
		return "", err
	}
	var b strings.Builder
	fmt.Fprintf(&b, "%s #%d (%s)\n", ui.Bold("Step"), rec.StepID, rec.SnapshotHash)
	fmt.Fprintf(&b, "Timestamp : %s\n", rec.Timestamp)
	fmt.Fprintf(&b, "Branch    : %s\n", rec.Branch)
	fmt.Fprintf(&b, "Agent/Tool: %s / %s\n", rec.Agent, rec.Tool)
	fmt.Fprintf(&b, "Status    : %s\n", ui.Pill(string(rec.Decision)))
	fmt.Fprintf(&b, "Target    : %s\n", rec.Target)
	if rec.EntryHash != "" {
		fmt.Fprintf(&b, "EntryHash : %s\n", rec.EntryHash)
	}
	if rec.Reason != "" {
		fmt.Fprintf(&b, "Reason    : %s\n", rec.Reason)
	}
	diffOut, err := e.DiffRange(fmt.Sprintf("%d", rec.StepID), pathspecs)
	if err == nil && strings.TrimSpace(diffOut) != "" {
		fmt.Fprintf(&b, "\n%s\n", diffOut)
	}
	return strings.TrimRight(b.String(), "\n"), nil
}

func matchesPathspecs(target string, pathspecs []string) bool {
	if len(pathspecs) == 0 {
		return true
	}
	t := filepath.ToSlash(target)
	for _, p := range pathspecs {
		p = filepath.ToSlash(strings.TrimSuffix(p, "/"))
		if t == p || strings.HasPrefix(t, p+"/") || strings.Contains(t, p) {
			return true
		}
	}
	return false
}

func (e *Engine) LogFiltered(limit int, oneline bool, pathspecs []string) (string, error) {
	records, err := e.ReadJournal()
	if err != nil {
		return "", err
	}
	if len(records) == 0 {
		return "", fmt.Errorf("journal is empty (run `wineguard init` first)")
	}
	var filtered []types.StepRecord
	for _, r := range records {
		if matchesPathspecs(r.Target, pathspecs) {
			filtered = append(filtered, r)
		}
	}
	if limit > 0 && len(filtered) > limit {
		filtered = filtered[len(filtered)-limit:]
	}
	if oneline {
		var b strings.Builder
		for _, r := range filtered {
			fmt.Fprintf(&b, "%-4d %-12s %-9s %-10s %s\n",
				r.StepID, r.SnapshotHash, ui.Pill(string(r.Decision)), r.Tool, r.Target)
		}
		return strings.TrimRight(b.String(), "\n"), nil
	}

	var b strings.Builder
	fmt.Fprintf(&b, "%-5s %-20s %-10s %-8s %-9s %-9s %-12s %s\n",
		ui.Bold("STEP"), ui.Bold("TIMESTAMP"), ui.Bold("BRANCH"), ui.Bold("AGENT"), ui.Bold("TOOL"), ui.Bold("STATUS"), ui.Bold("SNAP"), ui.Bold("TARGET"))
	fmt.Fprintf(&b, "%s\n", ui.Muted(strings.Repeat("─", 109)))
	for _, r := range filtered {
		target := r.Target
		if len(target) > 42 {
			target = target[:39] + "..."
		}
		ts := r.Timestamp
		if len(ts) > 19 {
			ts = ts[:19]
		}
		br := r.Branch
		if br == "" {
			br = "main"
		}
		fmt.Fprintf(&b, "%-5d %-20s %-10s %-8s %-9s %-9s %-12s %s\n",
			r.StepID, ts, br, r.Agent, r.Tool, ui.Pill(string(r.Decision)), r.SnapshotHash, target)
		if (r.Decision == types.DecisionBlocked || r.Decision == types.DecisionEscalated) && r.Reason != "" {
			fmt.Fprintf(&b, "      └─ [%s] %s\n", r.MatchedRuleID, r.Reason)
		}
	}
	return strings.TrimRight(b.String(), "\n"), nil
}

func (e *Engine) BranchList() (string, error) {
	var out string
	err := e.withLock(func() error {
		branches, err := e.listBranchesUnlocked()
		if err != nil {
			return err
		}
		out = strings.Join(branches, "\n")
		return nil
	})
	return out, err
}

func (e *Engine) BranchDelete(name string) error {
	return e.withLock(func() error {
		if name == e.currentBranchUnlocked() {
			return fmt.Errorf("cannot delete active branch %q", name)
		}
		return os.Remove(filepath.Join(e.refsHeadsDir(), name))
	})
}

func (e *Engine) BranchRename(oldName, newName string) error {
	return e.withLock(func() error {
		oldPath := filepath.Join(e.refsHeadsDir(), oldName)
		newPath := filepath.Join(e.refsHeadsDir(), newName)
		if err := os.Rename(oldPath, newPath); err != nil {
			return err
		}
		if e.currentBranchUnlocked() == oldName {
			return e.writeHeadRefUnlocked(newName)
		}
		return nil
	})
}

func (e *Engine) Tag(name, rev string) error {
	rec, err := e.ResolveRev(rev)
	if err != nil {
		return err
	}
	return e.withLock(func() error {
		if err := os.MkdirAll(e.refsTagsDir(), 0o755); err != nil {
			return err
		}
		return os.WriteFile(filepath.Join(e.refsTagsDir(), name), []byte(string(rec.SnapshotHash)+"\n"), 0o644)
	})
}

func (e *Engine) TagList() (string, error) {
	entries, err := os.ReadDir(e.refsTagsDir())
	if err != nil {
		return "", nil
	}
	var out []string
	for _, ent := range entries {
		if !ent.IsDir() {
			out = append(out, ent.Name())
		}
	}
	return strings.Join(out, "\n"), nil
}

func (e *Engine) TagDelete(name string) error {
	return e.withLock(func() error {
		p := filepath.Join(e.refsTagsDir(), name)
		if _, err := os.Stat(p); err != nil {
			return fmt.Errorf("tag %q not found", name)
		}
		return os.Remove(p)
	})
}

func (e *Engine) Fsck() (string, error) {
	var b strings.Builder
	err := e.withLock(func() error {
		records, err := e.readJournalUnlocked()
		if err != nil {
			return fmt.Errorf("journal.vault decrypt failed: %w", err)
		}
		prev := "genesis"
		for _, r := range records {
			if r.EntryHash != "" {
				if r.PrevHash != prev {
					return fmt.Errorf("journal hash chain broken at step %d: expected prev_hash %s, got %s", r.StepID, prev, r.PrevHash)
				}
				expected := computeEntryHash(prev, r)
				if r.EntryHash != expected {
					return fmt.Errorf("journal tampering detected at step %d: hash mismatch", r.StepID)
				}
				prev = r.EntryHash
			}
			if r.SnapshotHash != "" && (r.Decision == types.DecisionAllowed || r.Decision == types.DecisionWarned) {
				if _, cErr := e.ReadCommit(string(r.SnapshotHash)); cErr != nil {
					return fmt.Errorf("missing commit object %s at step %d: %w", r.SnapshotHash, r.StepID, cErr)
				}
			}
		}
		fmt.Fprintf(&b, "OK  journal.vault (%d step(s), hash chain verified)\n", len(records))

		for _, v := range []struct {
			file    string
			purpose string
		}{
			{"mcp_lock.vault", "mcp_lock"},
		} {
			p := filepath.Join(e.RepoRoot, ".wineguard", v.file)
			if _, statErr := os.Stat(p); statErr == nil {
				if _, decErr := vault.ReadEncryptedFile(p, v.purpose); decErr != nil {
					return fmt.Errorf("%s AES-256-GCM integrity failed: %w", v.file, decErr)
				}
				fmt.Fprintf(&b, "OK  %s (AES-256-GCM verified)\n", v.file)
			}
		}

		fmt.Fprintf(&b, "OK  native Zstd object store verified")
		return nil
	})
	return b.String(), err
}
