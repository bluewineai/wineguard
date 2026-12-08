package state

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"wineguard/cli/internal/config"
	"wineguard/cli/internal/ui"
	"wineguard/cli/internal/vault"
	"wineguard/cli/pkg/types"
)

func (e *Engine) Status() (string, error) {
	var out string
	err := e.withLock(func() error {
		if _, err := os.Stat(e.objectsDir()); os.IsNotExist(err) {
			return fmt.Errorf("wineguard not initialized in %s (run `wineguard init`)", e.RepoRoot)
		}
		branch := e.currentBranchUnlocked()
		records, _ := e.readJournalUnlocked()
		cfg, _ := config.LoadPolicy(e.RepoRoot)

		var lastStep types.StepID
		var blockedCount int
		for _, r := range records {
			lastStep = r.StepID
			if r.Decision == types.DecisionBlocked {
				blockedCount++
			}
		}
		ruleCount := 0
		mode := types.ModeEnforce
		if cfg != nil {
			ruleCount = len(cfg.Rules)
			if cfg.Mode != "" {
				mode = cfg.Mode
			}
		}
		branches, _ := e.listBranchesUnlocked()

		var b strings.Builder
		fmt.Fprintf(&b, "%s\n", ui.Bold("Wineguard Status"))
		fmt.Fprintf(&b, "  Mode          : %s\n", ui.Pill(string(mode)))
		fmt.Fprintf(&b, "  Branch        : %s\n", branch)
		fmt.Fprintf(&b, "  Latest Step   : #%d (%d blocked)\n", lastStep, blockedCount)
		fmt.Fprintf(&b, "  Rules         : %d active\n", ruleCount)
		if len(branches) > 0 {
			fmt.Fprintf(&b, "  Branches      : %s\n", strings.Join(branches, ", "))
		}
		if cs, cErr := e.LoadConflictState(); cErr == nil && len(cs.Conflicts) > 0 {
			fmt.Fprintf(&b, "  Conflicts (%s):\n", cs.Operation)
			var cPaths []string
			for p := range cs.Conflicts {
				cPaths = append(cPaths, p)
			}
			sortStrings(cPaths)
			for _, p := range cPaths {
				fmt.Fprintf(&b, "    UU %s\n", p)
			}
		}
		if bs, bErr := e.LoadBisectState(); bErr == nil && bs.Active {
			fmt.Fprintf(&b, "  Bisect        : ACTIVE (good=%d bad=%d)\n", bs.GoodStepID, bs.BadStepID)
		}
		out = strings.TrimRight(b.String(), "\n")
		return nil
	})
	return out, err
}

func (e *Engine) StatusShort() (string, error) {
	var out string
	err := e.withLock(func() error {
		if _, err := os.Stat(e.objectsDir()); os.IsNotExist(err) {
			return fmt.Errorf("wineguard not initialized")
		}
		_, headHash := e.readHeadRefUnlocked()
		headTree, err := e.ReadCommitTree(headHash)
		if err != nil {
			return err
		}
		curTree, _, err := e.captureWorkspaceTreeUnlocked()
		if err != nil {
			return err
		}

		var lines []string
		seen := make(map[string]bool)
		for p, ce := range curTree.Entries {
			seen[p] = true
			he, ok := headTree.Entries[p]
			if !ok {
				lines = append(lines, "A "+p)
			} else if ce.Blob != he.Blob {
				lines = append(lines, "M "+p)
			}
		}
		for p := range headTree.Entries {
			if !seen[p] {
				lines = append(lines, "D "+p)
			}
		}
		if cs, cErr := e.LoadConflictState(); cErr == nil {
			for p := range cs.Conflicts {
				lines = append(lines, "UU "+p)
			}
		}
		sortStrings(lines)
		out = strings.Join(lines, "\n")
		return nil
	})
	return out, err
}

func (e *Engine) listBranchesUnlocked() ([]string, error) {
	entries, err := os.ReadDir(e.refsHeadsDir())
	if err != nil {
		return nil, err
	}
	cur := e.currentBranchUnlocked()
	var out []string
	for _, ent := range entries {
		if ent.IsDir() {
			continue
		}
		name := ent.Name()
		if name == cur {
			out = append(out, "* "+name)
		} else {
			out = append(out, "  "+name)
		}
	}
	return out, nil
}

func (e *Engine) Fork(branchName, fromStep string) error {
	var startHash string
	if fromStep != "" {
		rec, err := e.ResolveRev(fromStep)
		if err != nil {
			return err
		}
		startHash = string(rec.SnapshotHash)
	}
	return e.withLock(func() error {
		if err := e.ensureShadowInitUnlocked(); err != nil {
			return err
		}
		_, curHash := e.readHeadRefUnlocked()
		if startHash == "" {
			startHash = curHash
		}
		if err := e.writeBranchRefUnlocked(branchName, startHash); err != nil {
			return err
		}
		if err := e.writeHeadRefUnlocked(branchName); err != nil {
			return err
		}
		if fromStep != "" {
			if tree, err := e.ReadCommitTree(startHash); err == nil {
				_ = e.restoreTreeUnlocked(tree, nil)
			}
		}
		_ = e.appendReflogUnlocked("fork", curHash, startHash, "branch "+branchName)
		records, _ := e.readJournalUnlocked()
		var nextID types.StepID = 1
		if len(records) > 0 {
			nextID = records[len(records)-1].StepID + 1
		}
		short := startHash
		if len(short) > 12 {
			short = short[:12]
		}
		return e.appendJournalUnlocked(types.StepRecord{
			StepID:       nextID,
			Timestamp:    time.Now().UTC().Format(time.RFC3339),
			SnapshotHash: types.SnapshotHash(short),
			Branch:       branchName,
			Agent:        "cli",
			Tool:         "Fork",
			Target:       fmt.Sprintf("forked branch '%s'", branchName),
			Decision:     types.DecisionAllowed,
		})
	})
}

func (e *Engine) Checkout(branchName string) error {
	return e.withLock(func() error {
		refPath := filepath.Join(e.refsHeadsDir(), branchName)
		data, err := os.ReadFile(refPath)
		if err != nil {
			return fmt.Errorf("branch %q not found", branchName)
		}
		targetHash := strings.TrimSpace(string(data))
		_, prevHash := e.readHeadRefUnlocked()
		e.writeOrigHeadUnlocked(prevHash)
		tree, err := e.ReadCommitTree(targetHash)
		if err != nil {
			return err
		}
		if err := e.restoreTreeUnlocked(tree, nil); err != nil {
			return err
		}
		if err := e.writeHeadRefUnlocked(branchName); err != nil {
			return err
		}
		_ = e.appendReflogUnlocked("checkout", prevHash, targetHash, branchName)
		return nil
	})
}

func (e *Engine) MergeBranch(branchName string) error {
	return e.withLock(func() error {
		refPath := filepath.Join(e.refsHeadsDir(), branchName)
		data, err := os.ReadFile(refPath)
		if err != nil {
			return fmt.Errorf("branch %q not found", branchName)
		}
		srcHash := strings.TrimSpace(string(data))
		_, curHash := e.readHeadRefUnlocked()
		e.writeOrigHeadUnlocked(curHash)

		srcTree, err := e.ReadCommitTree(srcHash)
		if err != nil {
			return err
		}
		preSnap, _ := e.snapshotUnlocked("pre-merge | backup before merging " + branchName)
		baseTree := &TreeObject{Entries: make(map[string]TreeEntry)}
		if baseHash := e.findMergeBaseUnlocked(curHash, srcHash); baseHash != "" {
			if bt, bErr := e.ReadCommitTree(baseHash); bErr == nil {
				baseTree = bt
			}
		}
		conflicts, err := e.apply3WayTreeConflicts(baseTree, srcTree, nil, nil, e.currentBranchUnlocked(), branchName)
		if err != nil {
			return err
		}
		if len(conflicts) > 0 {
			_ = e.saveConflictStateUnlocked(&ConflictState{
				Operation: "merge",
				PreOpHash: string(preSnap),
				Branch:    e.currentBranchUnlocked(),
				Target:    branchName,
				Timestamp: time.Now().UTC().Format(time.RFC3339),
				Conflicts: conflicts,
			})
			return fmt.Errorf("merge conflict merging %s (%d file(s)); resolve and run `wineguard merge --continue` or `wineguard merge --abort`", branchName, len(conflicts))
		}
		e.clearConflictStateUnlocked()
		mergedHash, err := e.snapshotUnlocked("merge counterfactual branch " + branchName)
		if err != nil {
			return err
		}
		_ = e.appendReflogUnlocked("merge", curHash, string(mergedHash), branchName)
		records, _ := e.readJournalUnlocked()
		var nextID types.StepID = 1
		if len(records) > 0 {
			nextID = records[len(records)-1].StepID + 1
		}
		return e.appendJournalUnlocked(types.StepRecord{
			StepID:       nextID,
			Timestamp:    time.Now().UTC().Format(time.RFC3339),
			SnapshotHash: mergedHash,
			Branch:       e.currentBranchUnlocked(),
			Agent:        "cli",
			Tool:         "MergeBranch",
			Target:       "merged branch " + branchName,
			Decision:     types.DecisionAllowed,
		})
	})
}

func (e *Engine) findMergeBaseUnlocked(hashA, hashB string) string {
	if hashA == "" || hashB == "" {
		return ""
	}
	ancestorsA := make(map[string]bool)
	queue := []string{hashA}
	for len(queue) > 0 {
		h := queue[0]
		queue = queue[1:]
		if h == "" || ancestorsA[h] {
			continue
		}
		ancestorsA[h] = true
		if c, err := e.ReadCommit(h); err == nil {
			queue = append(queue, c.Parents...)
		}
	}
	visitedB := make(map[string]bool)
	queueB := []string{hashB}
	for len(queueB) > 0 {
		h := queueB[0]
		queueB = queueB[1:]
		if h == "" || visitedB[h] {
			continue
		}
		visitedB[h] = true
		if ancestorsA[h] {
			return h
		}
		if c, err := e.ReadCommit(h); err == nil {
			queueB = append(queueB, c.Parents...)
		}
	}
	return ""
}

func (e *Engine) stashFile() string {
	return filepath.Join(e.RepoRoot, ".wineguard", "stash.vault")
}

func (e *Engine) Stash(action string, message ...string) (string, error) {
	msg := ""
	if len(message) > 0 {
		msg = strings.TrimSpace(strings.ReplaceAll(strings.ReplaceAll(message[0], "\n", " "), "|", " "))
	}
	var out string
	err := e.withLock(func() error {
		var stack []string
		if raw, rErr := vault.ReadEncryptedFile(e.stashFile(), "stash"); rErr == nil {
			for _, l := range strings.Split(strings.TrimSpace(string(raw)), "\n") {
				if l != "" {
					stack = append(stack, l)
				}
			}
		}

		parseEntry := func(entry string) (string, string) {
			if h, m, ok := strings.Cut(entry, "|"); ok {
				return h, m
			}
			return entry, ""
		}

		switch action {
		case "", "push":
			_, headHash := e.readHeadRefUnlocked()
			headTree, err := e.ReadCommitTree(headHash)
			if err != nil {
				return err
			}
			stashHash, err := e.snapshotUnlocked("wineguard-stash")
			if err != nil {
				return err
			}
			// Reset working tree and branch head back to pre-stash headHash
			if err := e.restoreTreeUnlocked(headTree, nil); err != nil {
				return err
			}
			br := e.currentBranchUnlocked()
			if br != "HEAD" {
				_ = e.writeBranchRefUnlocked(br, headHash)
			}
			entry := string(stashHash)
			if msg != "" {
				entry += "|" + msg
			}
			stack = append(stack, entry)
			_ = vault.WriteEncryptedFile(e.stashFile(), "stash", []byte(strings.Join(stack, "\n")+"\n"), 0o600)
			if msg != "" {
				out = fmt.Sprintf("Saved working tree to stash@{0} (%s: %s)", stashHash, msg)
			} else {
				out = fmt.Sprintf("Saved working tree to stash@{0} (%s)", stashHash)
			}

		case "pop":
			if len(stack) == 0 {
				return fmt.Errorf("stash is empty")
			}
			topHash, topMsg := parseEntry(stack[len(stack)-1])
			stack = stack[:len(stack)-1]
			tree, err := e.ReadCommitTree(topHash)
			if err != nil {
				return err
			}
			if err := e.restoreTreeUnlocked(tree, nil); err != nil {
				return err
			}
			_ = vault.WriteEncryptedFile(e.stashFile(), "stash", []byte(strings.Join(stack, "\n")+"\n"), 0o600)
			if topMsg != "" {
				out = fmt.Sprintf("Restored and dropped stash@{0} (%s: %s)", topHash, topMsg)
			} else {
				out = fmt.Sprintf("Restored and dropped stash@{0} (%s)", topHash)
			}

		case "list":
			if len(stack) == 0 {
				out = "(stash is empty)"
			} else {
				var lines []string
				for i := len(stack) - 1; i >= 0; i-- {
					h, m := parseEntry(stack[i])
					idx := len(stack) - 1 - i
					if m != "" {
						lines = append(lines, fmt.Sprintf("stash@{%d}: %s — %s", idx, h, m))
					} else {
						lines = append(lines, fmt.Sprintf("stash@{%d}: %s", idx, h))
					}
				}
				out = strings.Join(lines, "\n")
			}

		case "drop":
			if len(stack) == 0 {
				return fmt.Errorf("stash is empty")
			}
			topHash, _ := parseEntry(stack[len(stack)-1])
			stack = stack[:len(stack)-1]
			_ = vault.WriteEncryptedFile(e.stashFile(), "stash", []byte(strings.Join(stack, "\n")+"\n"), 0o600)
			out = fmt.Sprintf("Dropped stash@{0} (%s)", topHash)

		default:
			return fmt.Errorf("unknown stash action %q (use push|pop|list|drop)", action)
		}
		return nil
	})
	return out, err
}

func (e *Engine) GC(keepLast int) (string, error) {
	var out string
	err := e.withLock(func() error {
		if keepLast > 0 {
			records, err := e.readJournalUnlocked()
			if err == nil && len(records) > keepLast {
				trimmed := records[len(records)-keepLast:]
				_ = e.writeJournalUnlocked(trimmed)
			}
		}
		packed, packHash, pErr := e.PackLooseObjectsUnlocked()
		if pErr == nil && packed > 0 {
			out = fmt.Sprintf("Object store garbage collection complete (packed %d objects into pack-%s.pack).", packed, packHash)
		} else {
			out = "Object store garbage collection complete."
		}
		return nil
	})
	return out, err
}
