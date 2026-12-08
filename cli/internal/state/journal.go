package state

import (
	"bufio"
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"wineguard/cli/internal/ui"
	"wineguard/cli/internal/vault"
	"wineguard/cli/pkg/types"
)

func (e *Engine) readJournalUnlocked() ([]types.StepRecord, error) {
	data, err := vault.ReadEncryptedFile(e.JournalFile, "journal")
	if err != nil {
		if os.IsNotExist(err) {
			return nil, nil
		}
		return nil, err
	}
	var records []types.StepRecord
	scanner := bufio.NewScanner(bytes.NewReader(data))
	scanner.Buffer(make([]byte, 0, 64*1024), 4*1024*1024)
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" {
			continue
		}
		var rec types.StepRecord
		if err := json.Unmarshal([]byte(line), &rec); err == nil {
			records = append(records, rec)
		}
	}
	return records, scanner.Err()
}

func (e *Engine) writeJournalUnlocked(records []types.StepRecord) error {
	var buf bytes.Buffer
	for _, r := range records {
		b, err := json.Marshal(r)
		if err != nil {
			return err
		}
		buf.Write(b)
		buf.WriteByte('\n')
	}
	return vault.WriteEncryptedFile(e.JournalFile, "journal", buf.Bytes(), 0o600)
}

func computeEntryHash(prevHash string, rec types.StepRecord) string {
	rec.PrevHash = ""
	rec.EntryHash = ""
	canonical, _ := json.Marshal(rec)
	sum := sha256.Sum256(append([]byte(prevHash+"|"), canonical...))
	return hex.EncodeToString(sum[:])
}

func (e *Engine) appendJournalUnlocked(rec types.StepRecord) error {
	records, err := e.readJournalUnlocked()
	if err != nil {
		records = nil
	}
	prevHash := "genesis"
	if len(records) > 0 && records[len(records)-1].EntryHash != "" {
		prevHash = records[len(records)-1].EntryHash
	}
	rec.PrevHash = prevHash
	rec.EntryHash = computeEntryHash(prevHash, rec)
	records = append(records, rec)
	return e.writeJournalUnlocked(records)
}

func (e *Engine) Init() error {
	return e.withLock(func() error {
		if err := e.ensureShadowInitUnlocked(); err != nil {
			return err
		}
		records, err := e.readJournalUnlocked()
		if err != nil {
			return err
		}
		if len(records) > 0 {
			return nil
		}
		hash, err := e.snapshotUnlocked("init | baseline workspace state")
		if err != nil {
			return err
		}
		_ = e.appendReflogUnlocked("init", "", string(hash), "main")
		return e.appendJournalUnlocked(types.StepRecord{
			StepID:       1,
			Timestamp:    time.Now().UTC().Format(time.RFC3339),
			SnapshotHash: hash,
			Branch:       e.currentBranchUnlocked(),
			Agent:        "cli",
			Tool:         "Init",
			Target:       "baseline workspace state",
			Decision:     types.DecisionAllowed,
		})
	})
}

func (e *Engine) RecordStep(agent, tool, target string, decision types.StepDecision, ruleID, reason string) (types.StepRecord, error) {
	var rec types.StepRecord
	err := e.withLock(func() error {
		if err := e.ensureShadowInitUnlocked(); err != nil {
			return err
		}
		records, err := e.readJournalUnlocked()
		if err != nil {
			return err
		}
		var nextID types.StepID = 1
		if len(records) > 0 {
			nextID = records[len(records)-1].StepID + 1
		}

		var hash types.SnapshotHash
		var linesAdded, linesDeleted int
		var prevSnap string
		for i := len(records) - 1; i >= 0; i-- {
			if records[i].SnapshotHash != "" && (records[i].Decision == types.DecisionAllowed || records[i].Decision == types.DecisionWarned) {
				prevSnap = string(records[i].SnapshotHash)
				break
			}
		}
		if decision == types.DecisionAllowed || decision == types.DecisionWarned {
			msg := fmt.Sprintf("step:%d | agent:%s | tool:%s | %s", nextID, agent, tool, target)
			h, err := e.snapshotUnlocked(msg)
			if err != nil {
				return err
			}
			hash = h
			if prevSnap != "" && string(h) != prevSnap {
				if oldT, err1 := e.ReadCommitTree(prevSnap); err1 == nil {
					if newT, err2 := e.ReadCommitTree(string(h)); err2 == nil {
						ud := e.diffTrees(oldT, newT, nil)
						for _, line := range strings.Split(ud, "\n") {
							if strings.HasPrefix(line, "+") && !strings.HasPrefix(line, "+++") {
								linesAdded++
							} else if strings.HasPrefix(line, "-") && !strings.HasPrefix(line, "---") {
								linesDeleted++
							}
						}
					}
				}
			}
		} else {
			_, headHash := e.readHeadRefUnlocked()
			if len(headHash) > 12 {
				headHash = headHash[:12]
			}
			hash = types.SnapshotHash(headHash)
		}

		rec = types.StepRecord{
			StepID:          nextID,
			Timestamp:       time.Now().UTC().Format(time.RFC3339),
			SnapshotHash:    hash,
			Branch:          e.currentBranchUnlocked(),
			Agent:           agent,
			Tool:            tool,
			Target:          target,
			Decision:        decision,
			MatchedRuleID:   ruleID,
			Reason:          reason,
			LinesAdded:    linesAdded,
			LinesDeleted:  linesDeleted,
		}
		return e.appendJournalUnlocked(rec)
	})
	return rec, err
}

func (e *Engine) Checkpoint(agent, tool, detail string) error {
	_, err := e.RecordStep(agent, tool, detail, types.DecisionAllowed, "", "")
	return err
}

func (e *Engine) ReadJournal() ([]types.StepRecord, error) {
	var records []types.StepRecord
	err := e.withLock(func() error {
		var err error
		records, err = e.readJournalUnlocked()
		return err
	})
	return records, err
}

func (e *Engine) LatestStep() (*types.StepRecord, error) {
	records, err := e.ReadJournal()
	if err != nil {
		return nil, err
	}
	if len(records) == 0 {
		return nil, fmt.Errorf("no steps recorded yet")
	}
	last := records[len(records)-1]
	return &last, nil
}

func (e *Engine) StepCount() int64 {
	records, err := e.ReadJournal()
	if err != nil {
		return 0
	}
	return int64(len(records))
}

func (e *Engine) Log(limit int) (string, error) {
	return e.LogFiltered(limit, false, nil)
}

func (e *Engine) Diff(stepID types.StepID) (string, error) {
	return e.DiffRange(fmt.Sprintf("%d", stepID), nil)
}

type RewindOptions struct {
	IncludeSelf bool
	SkipSteps   map[types.StepID]bool
	SkipFiles   []string
	Patch       bool
}

func matchesSkipFile(rel string, skipFiles []string) bool {
	rel = filepath.ToSlash(rel)
	for _, pat := range skipFiles {
		pat = filepath.ToSlash(strings.TrimSpace(pat))
		if pat == "" {
			continue
		}
		if rel == pat || filepath.Base(rel) == pat {
			return true
		}
		if ok, _ := filepath.Match(pat, rel); ok {
			return true
		}
		if ok, _ := filepath.Match(pat, filepath.Base(rel)); ok {
			return true
		}
	}
	return false
}

func (e *Engine) Rewind(target string) error {
	return e.RewindWithOptions(target, RewindOptions{})
}

func (e *Engine) RewindWithOptions(target string, opts RewindOptions) error {
	targetResolved, err := e.ResolveRev(target)
	if err != nil {
		return err
	}

	return e.withLock(func() error {
		records, err := e.readJournalUnlocked()
		if err != nil {
			return err
		}
		if len(records) == 0 {
			return fmt.Errorf("no steps in journal")
		}

		targetIdx := -1
		for i := range records {
			if records[i].StepID == targetResolved.StepID && targetResolved.StepID != 0 {
				targetIdx = i
				break
			}
			if string(records[i].SnapshotHash) == string(targetResolved.SnapshotHash) {
				targetIdx = i
			}
		}
		if targetIdx < 0 {
			return fmt.Errorf("target revision %q not found in journal", target)
		}
		targetRec := &records[targetIdx]

		if opts.IncludeSelf {
			foundPrev := false
			for j := targetIdx - 1; j >= 0; j-- {
				if records[j].SnapshotHash != "" && (records[j].Decision == types.DecisionAllowed || records[j].Decision == types.DecisionWarned) {
					targetIdx = j
					targetRec = &records[j]
					foundPrev = true
					break
				}
			}
			if !foundPrev {
				return fmt.Errorf("cannot use --include-self on the initial baseline step")
			}
		}

		if targetRec.SnapshotHash == "" {
			return fmt.Errorf("step %d has no snapshot hash", targetRec.StepID)
		}

		_, prevHead := e.readHeadRefUnlocked()
		e.writeOrigHeadUnlocked(prevHead)
		_, _ = e.snapshotUnlocked("pre-rewind | backup before restoring " + target)

		targetTree, err := e.ReadCommitTree(string(targetRec.SnapshotHash))
		if err != nil {
			return fmt.Errorf("failed reading target tree: %w", err)
		}
		if opts.Patch {
			curTree, _, err := e.captureWorkspaceTreeUnlocked()
			if err != nil {
				return err
			}
			if err := e.applyInteractiveTreeRestore(curTree, targetTree, opts.SkipFiles, nil); err != nil {
				return err
			}
		} else {
			if err := e.restoreTreeUnlocked(targetTree, opts.SkipFiles); err != nil {
				return fmt.Errorf("rewind restore failed: %w", err)
			}
		}

		// Re-apply --skip steps via 3-way merge on top of the rewound state
		if len(opts.SkipSteps) > 0 {
			for i := targetIdx + 1; i < len(records); i++ {
				rec := records[i]
				if !opts.SkipSteps[rec.StepID] || rec.SnapshotHash == "" {
					continue
				}
				var prevHash types.SnapshotHash
				for k := i - 1; k >= 0; k-- {
					if records[k].SnapshotHash != "" && (records[k].Decision == types.DecisionAllowed || records[k].Decision == types.DecisionWarned) {
						prevHash = records[k].SnapshotHash
						break
					}
				}
				if prevHash == "" || prevHash == rec.SnapshotHash {
					continue
				}
				baseTree, _ := e.ReadCommitTree(string(prevHash))
				stepTree, _ := e.ReadCommitTree(string(rec.SnapshotHash))
				_, _ = e.apply3WayTreeConflicts(baseTree, stepTree, opts.SkipFiles, nil, "rewind", fmt.Sprintf("step-%d", rec.StepID))
			}
		}

		rewoundHash, err := e.snapshotUnlocked(fmt.Sprintf("rewound | restored state to step %d (%s)", targetRec.StepID, targetRec.SnapshotHash))
		if err != nil {
			return err
		}
		_ = e.appendReflogUnlocked("rewind", prevHead, string(rewoundHash), fmt.Sprintf("to step %d", targetRec.StepID))
		nextID := records[len(records)-1].StepID + 1
		return e.appendJournalUnlocked(types.StepRecord{
			StepID:       nextID,
			Timestamp:    time.Now().UTC().Format(time.RFC3339),
			SnapshotHash: rewoundHash,
			Branch:       e.currentBranchUnlocked(),
			Agent:        "cli",
			Tool:         "Rewind",
			Target:       fmt.Sprintf("rewound to step %d (%s)", targetRec.StepID, targetRec.SnapshotHash),
			Decision:     types.DecisionRewound,
		})
	})
}

func (e *Engine) Undo(stepID types.StepID, skipFiles []string) error {
	return e.UndoWithOptions(fmt.Sprintf("%d", stepID), skipFiles, nil, false)
}

func (e *Engine) UndoWithPathspec(rev string, skipFiles, pathspecs []string) error {
	return e.UndoWithOptions(rev, skipFiles, pathspecs, false)
}

func (e *Engine) UndoWithOptions(rev string, skipFiles, pathspecs []string, patchMode bool) error {
	resolved, err := e.ResolveRev(rev)
	if err != nil {
		return err
	}

	var hasConflict bool
	err = e.withLock(func() error {
		records, err := e.readJournalUnlocked()
		if err != nil {
			return err
		}
		var targetRec *types.StepRecord
		var prevHash types.SnapshotHash
		for i := range records {
			if records[i].StepID == resolved.StepID {
				targetRec = &records[i]
				break
			}
		}
		if targetRec == nil {
			return fmt.Errorf("step %d not found", resolved.StepID)
		}
		if targetRec.SnapshotHash != "" {
			if targetCommit, cErr := e.ReadCommit(string(targetRec.SnapshotHash)); cErr == nil && len(targetCommit.Parents) > 0 && targetCommit.Parents[0] != "" {
				prevHash = types.SnapshotHash(targetCommit.Parents[0])
			}
		}
		if prevHash == "" {
			for i := range records {
				if records[i].StepID == targetRec.StepID {
					break
				}
				if records[i].Branch == targetRec.Branch && records[i].SnapshotHash != "" && (records[i].Decision == types.DecisionAllowed || records[i].Decision == types.DecisionWarned) {
					prevHash = records[i].SnapshotHash
				}
			}
		}

		_, prevHead := e.readHeadRefUnlocked()
		e.writeOrigHeadUnlocked(prevHead)
		preSnap, _ := e.snapshotUnlocked(fmt.Sprintf("pre-undo | backup before undoing step %d", targetRec.StepID))

		effectiveSkip := append([]string{}, skipFiles...)

		if prevHash != "" && targetRec.SnapshotHash != "" && prevHash != targetRec.SnapshotHash {
			stepAfterTree, err := e.ReadCommitTree(string(targetRec.SnapshotHash))
			if err != nil {
				return err
			}
			stepBeforeTree, err := e.ReadCommitTree(string(prevHash))
			if err != nil {
				return err
			}

			if patchMode {
				if err := e.applyInteractiveTreeRestore(stepAfterTree, stepBeforeTree, effectiveSkip, pathspecs); err != nil {
					return err
				}
			} else {
				// 3-way commutative merge: base=stepAfter, target=stepBefore, current=working tree
				conflicts, mErr := e.apply3WayTreeConflicts(stepAfterTree, stepBeforeTree, effectiveSkip, pathspecs, "current", fmt.Sprintf("undo step-%d", targetRec.StepID))
				if mErr != nil {
					return mErr
				}
				if len(conflicts) > 0 {
					hasConflict = true
					_ = e.saveConflictStateUnlocked(&ConflictState{
						Operation: "undo",
						PreOpHash: string(preSnap),
						Branch:    e.currentBranchUnlocked(),
						Target:    fmt.Sprintf("step %d", targetRec.StepID),
						Timestamp: time.Now().UTC().Format(time.RFC3339),
						Conflicts: conflicts,
					})
					return nil
				}
			}
		}

		e.clearConflictStateUnlocked()

		undoHash, err := e.snapshotUnlocked(fmt.Sprintf("undo | reverted step %d", targetRec.StepID))
		if err != nil {
			return err
		}
		_ = e.appendReflogUnlocked("undo", prevHead, string(undoHash), fmt.Sprintf("step %d", targetRec.StepID))
		nextID := records[len(records)-1].StepID + 1
		return e.appendJournalUnlocked(types.StepRecord{
			StepID:       nextID,
			Timestamp:    time.Now().UTC().Format(time.RFC3339),
			SnapshotHash: undoHash,
			Branch:       e.currentBranchUnlocked(),
			Agent:        "cli",
			Tool:         "Undo",
			Target:       fmt.Sprintf("undid step %d", targetRec.StepID),
			Decision:     types.DecisionRewound,
		})
	})
	if err != nil {
		return err
	}
	if hasConflict {
		return fmt.Errorf("3-way undo conflict: overlapping edits in working tree; resolve conflict markers (<<<<<<< current)")
	}
	return nil
}

// CherryPick applies the forward diff of a single step (<rev>) onto the current branch via 3-way merge.
func (e *Engine) CherryPick(rev string) error {
	resolved, err := e.ResolveRev(rev)
	if err != nil {
		return err
	}
	var hasConflict bool
	err = e.withLock(func() error {
		records, err := e.readJournalUnlocked()
		if err != nil {
			return err
		}
		var targetRec *types.StepRecord
		var prevHash types.SnapshotHash
		for i := range records {
			if records[i].StepID == resolved.StepID {
				targetRec = &records[i]
				break
			}
		}
		if targetRec == nil || targetRec.SnapshotHash == "" {
			return fmt.Errorf("step %q has no snapshot to cherry-pick", rev)
		}
		if targetCommit, cErr := e.ReadCommit(string(targetRec.SnapshotHash)); cErr == nil && len(targetCommit.Parents) > 0 && targetCommit.Parents[0] != "" {
			prevHash = types.SnapshotHash(targetCommit.Parents[0])
		}
		if prevHash == "" {
			for i := range records {
				if records[i].StepID == targetRec.StepID {
					break
				}
				if records[i].Branch == targetRec.Branch && records[i].SnapshotHash != "" && (records[i].Decision == types.DecisionAllowed || records[i].Decision == types.DecisionWarned) {
					prevHash = records[i].SnapshotHash
				}
			}
		}

		_, curHead := e.readHeadRefUnlocked()
		e.writeOrigHeadUnlocked(curHead)
		preSnap, _ := e.snapshotUnlocked(fmt.Sprintf("pre-cherry-pick | backup before %s", rev))

		parentTree := &TreeObject{Entries: make(map[string]TreeEntry)}
		if prevHash != "" {
			if pt, pErr := e.ReadCommitTree(string(prevHash)); pErr == nil {
				parentTree = pt
			}
		}
		stepTree, err := e.ReadCommitTree(string(targetRec.SnapshotHash))
		if err != nil {
			return err
		}

		conflicts, mErr := e.apply3WayTreeConflicts(parentTree, stepTree, nil, nil, "HEAD", fmt.Sprintf("cherry-pick step-%d", targetRec.StepID))
		if mErr != nil {
			return mErr
		}
		if len(conflicts) > 0 {
			hasConflict = true
			_ = e.saveConflictStateUnlocked(&ConflictState{
				Operation: "cherry-pick",
				PreOpHash: string(preSnap),
				Branch:    e.currentBranchUnlocked(),
				Target:    fmt.Sprintf("step %d", targetRec.StepID),
				Timestamp: time.Now().UTC().Format(time.RFC3339),
				Conflicts: conflicts,
			})
			return nil
		}
		e.clearConflictStateUnlocked()

		cpHash, err := e.snapshotUnlocked(fmt.Sprintf("cherry-pick | applied step %d", targetRec.StepID))
		if err != nil {
			return err
		}
		_ = e.appendReflogUnlocked("cherry-pick", curHead, string(cpHash), fmt.Sprintf("step %d", targetRec.StepID))
		nextID := records[len(records)-1].StepID + 1
		return e.appendJournalUnlocked(types.StepRecord{
			StepID:       nextID,
			Timestamp:    time.Now().UTC().Format(time.RFC3339),
			SnapshotHash: cpHash,
			Branch:       e.currentBranchUnlocked(),
			Agent:        "cli",
			Tool:         "CherryPick",
			Target:       fmt.Sprintf("cherry-picked step %d", targetRec.StepID),
			Decision:     types.DecisionAllowed,
		})
	})
	if err != nil {
		return err
	}
	if hasConflict {
		return fmt.Errorf("cherry-pick conflict; resolve markers and run `wineguard cherry-pick --continue` or `wineguard cherry-pick --abort`")
	}
	return nil
}

func (e *Engine) apply3WayTreeConflicts(baseTree, targetTree *TreeObject, skipFiles, pathspecs []string, labelCur, labelTgt string) (map[string]ConflictEntry, error) {
	seen := make(map[string]bool)
	var paths []string
	for p := range baseTree.Entries {
		seen[p] = true
		paths = append(paths, p)
	}
	for p := range targetTree.Entries {
		if !seen[p] {
			paths = append(paths, p)
		}
	}
	sortStrings(paths)

	conflicts := make(map[string]ConflictEntry)
	for _, p := range paths {
		if len(pathspecs) > 0 && !matchesPathspecs(p, pathspecs) {
			continue
		}
		if matchesSkipFile(p, skipFiles) {
			continue
		}
		be, hasBase := baseTree.Entries[p]
		te, hasTgt := targetTree.Entries[p]
		if hasBase && hasTgt && be.Blob == te.Blob && be.Mode == te.Mode {
			continue
		}

		var baseBytes, tgtBytes []byte
		if hasBase {
			if b, err := e.ReadBlob(be.Blob); err == nil {
				baseBytes = b
			}
		}
		if hasTgt {
			if b, err := e.ReadBlob(te.Blob); err == nil {
				tgtBytes = b
			}
		}

		full := filepath.Join(e.RepoRoot, filepath.FromSlash(p))
		curBytes, curErr := os.ReadFile(full)

		perm := os.FileMode(te.Mode)
		if perm == 0 {
			perm = os.FileMode(be.Mode)
		}
		if perm == 0 {
			perm = 0o644
		}

		// File was created by this step (not in target) and still matches base (or already absent) -> remove & prune empty dirs
		if !hasTgt {
			if curErr != nil {
				continue
			}
			if string(curBytes) == string(baseBytes) {
				_ = os.Remove(full)
				pruneEmptyParents(e.RepoRoot, filepath.Dir(full))
				continue
			}
		}
		// File was deleted by this step (not in base, present in target)
		if !hasBase && hasTgt && curErr != nil {
			_ = os.MkdirAll(filepath.Dir(full), 0o755)
			_ = os.WriteFile(full, tgtBytes, perm)
			_ = os.Chmod(full, perm)
			continue
		}

		// Binary-safe conflict handling: never inject conflict markers into binary files
		if IsBinaryData(baseBytes) || IsBinaryData(tgtBytes) || (curErr == nil && IsBinaryData(curBytes)) {
			if curErr == nil && hasTgt && string(curBytes) == string(tgtBytes) {
				// Both sides already have identical binary content; no conflict.
			} else if curErr == nil && string(curBytes) == string(baseBytes) {
				if hasTgt {
					_ = os.MkdirAll(filepath.Dir(full), 0o755)
					if err := os.WriteFile(full, tgtBytes, perm); err != nil {
						return conflicts, err
					}
					_ = os.Chmod(full, perm)
				} else {
					_ = os.Remove(full)
				}
			} else if string(tgtBytes) == string(baseBytes) {
				// Target unchanged; keep ours
			} else {
				oursHash := ""
				if curErr == nil {
					oursHash, _ = e.writeObjectUnlocked("blob", curBytes)
				}
				conflicts[p] = ConflictEntry{
					Path:       p,
					OursBlob:   oursHash,
					TheirsBlob: te.Blob,
					BaseBlob:   be.Blob,
					Mode:       uint32(perm),
					IsBinary:   true,
				}
			}
			continue
		}

		merged, conflict := Merge3Way(string(curBytes), string(baseBytes), string(tgtBytes), labelCur, labelTgt)
		if conflict {
			oursHash := ""
			if curErr == nil {
				oursHash, _ = e.writeObjectUnlocked("blob", curBytes)
			}
			conflicts[p] = ConflictEntry{
				Path:       p,
				OursBlob:   oursHash,
				TheirsBlob: te.Blob,
				BaseBlob:   be.Blob,
				Mode:       uint32(perm),
				IsBinary:   false,
			}
		}
		_ = os.MkdirAll(filepath.Dir(full), 0o755)
		if err := os.WriteFile(full, []byte(merged), perm); err != nil {
			return conflicts, err
		}
		_ = os.Chmod(full, perm)
	}
	return conflicts, nil
}

func pruneEmptyParents(repoRoot, dir string) {
	cleanRoot := filepath.Clean(repoRoot)
	for {
		cleanDir := filepath.Clean(dir)
		if cleanDir == cleanRoot || cleanDir == "." || cleanDir == "/" || len(cleanDir) <= len(cleanRoot) {
			return
		}
		entries, err := os.ReadDir(cleanDir)
		if err != nil || len(entries) > 0 {
			return
		}
		if err := os.Remove(cleanDir); err != nil {
			return
		}
		dir = filepath.Dir(cleanDir)
	}
}

func (e *Engine) applyInteractiveTreeRestore(curTree, targetTree *TreeObject, skipFiles, pathspecs []string) error {
	seen := make(map[string]bool)
	var paths []string
	for p := range curTree.Entries {
		seen[p] = true
		paths = append(paths, p)
	}
	for p := range targetTree.Entries {
		if !seen[p] {
			paths = append(paths, p)
		}
	}
	sortStrings(paths)

	reader := bufio.NewReader(os.Stdin)
	applyAll := false
	for _, p := range paths {
		if len(pathspecs) > 0 && !matchesPathspecs(p, pathspecs) {
			continue
		}
		if matchesSkipFile(p, skipFiles) {
			continue
		}
		ce, hasCur := curTree.Entries[p]
		te, hasTgt := targetTree.Entries[p]
		if hasCur && hasTgt && ce.Blob == te.Blob {
			continue
		}
		var curBytes, tgtBytes []byte
		if hasCur {
			if b, err := e.ReadBlob(ce.Blob); err == nil {
				curBytes = b
			}
		}
		if hasTgt {
			if b, err := e.ReadBlob(te.Blob); err == nil {
				tgtBytes = b
			}
		}
		full := filepath.Join(e.RepoRoot, filepath.FromSlash(p))
		perm := os.FileMode(te.Mode)
		if perm == 0 {
			perm = 0o644
		}

		if IsBinaryData(curBytes) || IsBinaryData(tgtBytes) {
			applyBin := applyAll
			if !applyAll {
				fmt.Printf("Binary file %s differs. Apply? [y,n,q,a] ", p)
				line, _ := reader.ReadString('\n')
				switch strings.ToLower(strings.TrimSpace(line)) {
				case "y":
					applyBin = true
				case "a":
					applyAll = true
					applyBin = true
				case "q":
					return nil
				}
			}
			if applyBin {
				if !hasTgt {
					_ = os.Remove(full)
				} else {
					_ = os.MkdirAll(filepath.Dir(full), 0o755)
					_ = os.WriteFile(full, tgtBytes, perm)
					_ = os.Chmod(full, perm)
				}
			}
			continue
		}

		curText := string(curBytes)
		tgtText := string(tgtBytes)
		hunks := BuildHunks(curText, tgtText)
		if len(hunks) == 0 {
			continue
		}

		var selected []DiffHunk
		skipRestOfFile := false
		for i := 0; i < len(hunks); i++ {
			if skipRestOfFile {
				break
			}
			h := hunks[i]
			if applyAll {
				selected = append(selected, h)
				continue
			}
			hDiff := fmt.Sprintf("--- a/%s\n+++ b/%s\n@@ -%d,%d +%d,%d @@\n%s",
				p, p, h.OldStart, h.OldCount, h.NewStart, h.NewCount, strings.Join(h.Lines, "\n"))
			fmt.Println(ui.FormatDiff(hDiff))
		ask:
			fmt.Print("Apply this hunk? [y,n,q,a,d,s,?] ")
			line, _ := reader.ReadString('\n')
			switch strings.ToLower(strings.TrimSpace(line)) {
			case "y":
				selected = append(selected, h)
			case "n":
			case "d":
				skipRestOfFile = true
			case "a":
				applyAll = true
				selected = append(selected, h)
			case "s":
				sub := SplitHunk(h)
				if len(sub) > 1 {
					rest := append([]DiffHunk{}, sub...)
					rest = append(rest, hunks[i+1:]...)
					hunks = append(hunks[:i], rest...)
					i--
				} else {
					fmt.Println("Hunk cannot be split further.")
					goto ask
				}
			case "q":
				return nil
			default:
				fmt.Println("y - apply hunk; n - skip; s - split hunk; a - apply all; d - skip file; q - quit")
				goto ask
			}
		}
		if len(selected) > 0 {
			if !hasTgt && len(selected) == len(hunks) {
				_ = os.Remove(full)
			} else {
				outText := ApplySelectedHunks(curText, selected)
				_ = os.MkdirAll(filepath.Dir(full), 0o755)
				_ = os.WriteFile(full, []byte(outText), perm)
				_ = os.Chmod(full, perm)
			}
		}
	}
	return nil
}
