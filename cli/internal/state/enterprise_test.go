package state

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"wineguard/cli/pkg/types"
)

func TestStatCachedIndexAndFileModes(t *testing.T) {
	dir := t.TempDir()
	script := filepath.Join(dir, "run.sh")
	if err := os.WriteFile(script, []byte("#!/bin/sh\necho hi\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	eng := NewEngine(dir)
	if err := eng.Init(); err != nil {
		t.Fatalf("Init: %v", err)
	}
	if _, err := os.Stat(eng.indexPath()); err != nil {
		t.Fatalf("expected index.vault to be created: %v", err)
	}

	// Overwrite with 0644 and non-exec content, then rewind to step 1 and verify 0755 is restored
	if err := os.WriteFile(script, []byte("broken"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := eng.RecordStep("agent", "Write", "run.sh", types.DecisionAllowed, "", ""); err != nil {
		t.Fatal(err)
	}
	if err := eng.Rewind("1"); err != nil {
		t.Fatalf("Rewind: %v", err)
	}
	info, err := os.Stat(script)
	if err != nil {
		t.Fatal(err)
	}
	if info.Mode().Perm()&0o111 == 0 {
		t.Fatalf("expected executable 0755 bit restored, got %o", info.Mode().Perm())
	}
}

func TestMyersShiftedHunkUndoAndConflictAbort(t *testing.T) {
	dir := t.TempDir()
	target := filepath.Join(dir, "app.txt")
	var base []string
	for i := 1; i <= 60; i++ {
		base = append(base, fmt.Sprintf("line-%02d", i))
	}
	if err := os.WriteFile(target, []byte(strings.Join(base, "\n")+"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	eng := NewEngine(dir)
	if err := eng.Init(); err != nil {
		t.Fatal(err)
	}

	// Step 2: modify lines 40..42
	step2Lines := append([]string{}, base...)
	step2Lines[39] = "step2-edit-40"
	step2Lines[40] = "step2-edit-41"
	if err := os.WriteFile(target, []byte(strings.Join(step2Lines, "\n")+"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	rec2, err := eng.RecordStep("agent", "Edit", "app.txt", types.DecisionAllowed, "", "")
	if err != nil {
		t.Fatal(err)
	}

	// Step 3: insert 25 lines at line 1 (shifting lines 40..42 down to 65..67)
	var prepended []string
	for i := 1; i <= 25; i++ {
		prepended = append(prepended, fmt.Sprintf("header-%02d", i))
	}
	step3Lines := append(prepended, step2Lines...)
	if err := os.WriteFile(target, []byte(strings.Join(step3Lines, "\n")+"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := eng.RecordStep("agent", "Edit", "app.txt", types.DecisionAllowed, "", ""); err != nil {
		t.Fatal(err)
	}

	// Undo step 2: shifted lines must revert cleanly while prepended 25 lines stay intact
	if err := eng.UndoWithOptions(fmt.Sprintf("%d", rec2.StepID), nil, nil, false); err != nil {
		t.Fatalf("expected clean shifted-line undo, got: %v", err)
	}
	gotBytes, _ := os.ReadFile(target)
	got := string(gotBytes)
	if !strings.Contains(got, "header-01") || !strings.Contains(got, "header-25") {
		t.Fatalf("expected prepended header lines preserved, got:\n%s", got)
	}
	if strings.Contains(got, "step2-edit-40") || !strings.Contains(got, "line-40") {
		t.Fatalf("expected step 2 edit reverted, got:\n%s", got)
	}

	// Now test overlapping conflict + status UU + --abort
	if err := os.WriteFile(target, []byte("conflict-step-a\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	recA, _ := eng.RecordStep("agent", "Edit", "app.txt", types.DecisionAllowed, "", "")
	if err := os.WriteFile(target, []byte("conflict-step-b\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	_, _ = eng.RecordStep("agent", "Edit", "app.txt", types.DecisionAllowed, "", "")

	undoErr := eng.UndoWithOptions(fmt.Sprintf("%d", recA.StepID), nil, nil, false)
	if undoErr == nil {
		t.Fatalf("expected 3-way undo conflict")
	}
	short, _ := eng.StatusShort()
	if !strings.Contains(short, "UU app.txt") {
		t.Fatalf("expected UU app.txt in short status, got:\n%s", short)
	}
	if err := eng.AbortConflict("undo"); err != nil {
		t.Fatalf("AbortConflict: %v", err)
	}
	restored, _ := os.ReadFile(target)
	if string(restored) != "conflict-step-b\n" {
		t.Fatalf("expected pre-undo content restored after abort, got %q", string(restored))
	}
}

func TestBinaryConflictSafety(t *testing.T) {
	dir := t.TempDir()
	binPath := filepath.Join(dir, "blob.bin")
	if err := os.WriteFile(binPath, []byte{0x00, 0x01, 0x02, 0x03}, 0o644); err != nil {
		t.Fatal(err)
	}
	eng := NewEngine(dir)
	if err := eng.Init(); err != nil {
		t.Fatal(err)
	}

	if err := os.WriteFile(binPath, []byte{0x00, 0xAA, 0xBB, 0xCC}, 0o644); err != nil {
		t.Fatal(err)
	}
	rec2, _ := eng.RecordStep("agent", "Write", "blob.bin", types.DecisionAllowed, "", "")

	diffOut, err := eng.DiffRange(fmt.Sprintf("%d", rec2.StepID), nil)
	if err != nil {
		t.Fatalf("DiffRange: %v", err)
	}
	if !strings.Contains(diffOut, "Binary files") {
		t.Fatalf("expected binary diff notice, got:\n%s", diffOut)
	}

	// Concurrent binary modification -> conflict without injecting text markers
	if err := os.WriteFile(binPath, []byte{0x00, 0xFF, 0xEE, 0xDD}, 0o644); err != nil {
		t.Fatal(err)
	}
	_, _ = eng.RecordStep("agent", "Write", "blob.bin", types.DecisionAllowed, "", "")

	if err := eng.UndoWithOptions(fmt.Sprintf("%d", rec2.StepID), nil, nil, false); err == nil {
		t.Fatalf("expected binary conflict on undo")
	}
	afterBin, _ := os.ReadFile(binPath)
	if strings.Contains(string(afterBin), "<<<<<<<") {
		t.Fatalf("binary file must never contain text conflict markers")
	}
	if err := eng.ResolveConflict("blob.bin", "theirs"); err != nil {
		t.Fatalf("ResolveConflict: %v", err)
	}
	if err := eng.ContinueConflict("undo"); err != nil {
		t.Fatalf("ContinueConflict: %v", err)
	}
}

func TestBisectSearchAndClean(t *testing.T) {
	dir := t.TempDir()
	f := filepath.Join(dir, "code.txt")
	if err := os.WriteFile(f, []byte("ok\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	eng := NewEngine(dir)
	if err := eng.Init(); err != nil {
		t.Fatal(err)
	}

	for step := 2; step <= 6; step++ {
		content := fmt.Sprintf("v%d\n", step)
		if step >= 4 {
			content = fmt.Sprintf("v%d BUG_MARKER\n", step)
		}
		if err := os.WriteFile(f, []byte(content), 0o644); err != nil {
			t.Fatal(err)
		}
		if _, err := eng.RecordStep("agent", "Write", "code.txt", types.DecisionAllowed, "", ""); err != nil {
			t.Fatal(err)
		}
	}

	// Pickaxe search
	matches, err := eng.SearchJournal("BUG_MARKER", true, 10)
	if err != nil {
		t.Fatalf("SearchJournal: %v", err)
	}
	if len(matches) == 0 || matches[0].StepID != 4 {
		t.Fatalf("expected step 4 to introduce BUG_MARKER, got %+v", matches)
	}

	// Automated bisect run
	if err := eng.BisectStart(); err != nil {
		t.Fatal(err)
	}
	if _, err := eng.BisectMark("good", "1"); err != nil {
		t.Fatal(err)
	}
	if _, err := eng.BisectMark("bad", "6"); err != nil {
		t.Fatal(err)
	}
	res, err := eng.BisectRun([]string{"sh", "-c", "! grep -q BUG_MARKER code.txt"})
	if err != nil {
		t.Fatalf("BisectRun: %v", err)
	}
	if !strings.Contains(res, "Step 4 is the first bad step") {
		t.Fatalf("expected Step 4 as first bad step, got: %s", res)
	}
	if err := eng.BisectReset(); err != nil {
		t.Fatalf("BisectReset: %v", err)
	}

	// Clean untracked
	rogue := filepath.Join(dir, "rogue.tmp")
	_ = os.WriteFile(rogue, []byte("junk"), 0o644)
	cleaned, err := eng.CleanUntracked("HEAD", true)
	if err != nil {
		t.Fatalf("CleanUntracked: %v", err)
	}
	if len(cleaned) != 1 || cleaned[0] != "rogue.tmp" {
		t.Fatalf("expected rogue.tmp cleaned, got %v", cleaned)
	}
	if _, err := os.Stat(rogue); !os.IsNotExist(err) {
		t.Fatalf("expected rogue.tmp deleted")
	}
}

func TestStatCacheZeroRehashAndSQLiteBinaryRollback(t *testing.T) {
	dir := t.TempDir()
	dbFile := filepath.Join(dir, "store.sqlite")
	txtFile := filepath.Join(dir, "notes.txt")
	// SQLite magic header + null bytes -> binary file
	sqliteV1 := append([]byte("SQLite format 3\x00"), []byte("v1-row-data")...)
	_ = os.WriteFile(dbFile, sqliteV1, 0o644)
	_ = os.WriteFile(txtFile, []byte("unchanged\n"), 0o644)

	eng := NewEngine(dir)
	if err := eng.Init(); err != nil {
		t.Fatal(err)
	}
	idx1 := eng.loadIndexUnlocked()
	cachedNotes, ok := idx1.Entries["notes.txt"]
	if !ok || cachedNotes.Blob == "" {
		t.Fatalf("expected notes.txt cached in index.vault")
	}

	// Mutate only store.sqlite directly (simulating agent bash sqlite3 call)
	sqliteV2 := append([]byte("SQLite format 3\x00"), []byte("v2-mutated-data")...)
	_ = os.WriteFile(dbFile, sqliteV2, 0o644)
	rec2, err := eng.RecordStep("agent", "Bash", "store.sqlite", types.DecisionAllowed, "", "")
	if err != nil {
		t.Fatal(err)
	}

	// Undo step 2 -> store.sqlite must roll back cleanly to sqliteV1 without binary corruption
	if err := eng.UndoWithOptions(fmt.Sprintf("%d", rec2.StepID), nil, nil, false); err != nil {
		t.Fatalf("Undo SQLite binary step: %v", err)
	}
	gotDB, _ := os.ReadFile(dbFile)
	if string(gotDB) != string(sqliteV1) {
		t.Fatalf("expected sqliteV1 restored, got %q", string(gotDB))
	}
}

func TestSplitHunkAndApplySelected(t *testing.T) {
	oldText := "a\nb\nc\nd\ne\nf\ng\n"
	newText := "a\nB_EDIT\nc\nd\ne\nF_EDIT\ng\n"
	hunks := BuildHunks(oldText, newText)
	if len(hunks) != 1 {
		t.Fatalf("expected 1 merged hunk initially, got %d", len(hunks))
	}
	sub := SplitHunk(hunks[0])
	if len(sub) != 2 {
		t.Fatalf("expected SplitHunk to yield 2 sub-hunks, got %d", len(sub))
	}
	// Apply only the first sub-hunk (B_EDIT), leaving 'f' untouched
	applied := ApplySelectedHunks(oldText, []DiffHunk{sub[0]})
	if !strings.Contains(applied, "B_EDIT") || !strings.Contains(applied, "\nf\n") || strings.Contains(applied, "F_EDIT") {
		t.Fatalf("unexpected selective hunk apply result:\n%s", applied)
	}
}

func TestOrigHeadCherryPickAndPackfileGC(t *testing.T) {
	dir := t.TempDir()
	f := filepath.Join(dir, "main.txt")
	_ = os.WriteFile(f, []byte("base\n"), 0o644)

	eng := NewEngine(dir)
	if err := eng.Init(); err != nil {
		t.Fatal(err)
	}

	// Fork to exp branch and make a step
	if err := eng.Fork("exp", ""); err != nil {
		t.Fatal(err)
	}
	_ = os.WriteFile(f, []byte("base\nfrom-exp\n"), 0o644)
	expRec, err := eng.RecordStep("agent", "Edit", "main.txt", types.DecisionAllowed, "", "")
	if err != nil {
		t.Fatal(err)
	}

	// Switch back to main (sets ORIG_HEAD) and cherry-pick expRec
	if err := eng.Checkout("main"); err != nil {
		t.Fatal(err)
	}
	if err := eng.CherryPick(fmt.Sprintf("%d", expRec.StepID)); err != nil {
		t.Fatalf("CherryPick: %v", err)
	}
	got, _ := os.ReadFile(f)
	if !strings.Contains(string(got), "from-exp") {
		t.Fatalf("expected cherry-picked content, got %q", string(got))
	}

	// Rewind to step 1, then recover via ORIG_HEAD!
	if err := eng.Rewind("1"); err != nil {
		t.Fatal(err)
	}
	if err := eng.Rewind("ORIG_HEAD"); err != nil {
		t.Fatalf("Rewind ORIG_HEAD: %v", err)
	}
	recovered, _ := os.ReadFile(f)
	if !strings.Contains(string(recovered), "from-exp") {
		t.Fatalf("expected ORIG_HEAD recovery to restore cherry-picked content, got %q", string(recovered))
	}

	// Pack loose objects via GC and verify packed reads still work
	gcOut, err := eng.GC(0)
	if err != nil {
		t.Fatalf("GC: %v", err)
	}
	if !strings.Contains(gcOut, "packed") {
		t.Fatalf("expected GC to pack loose objects, got: %s", gcOut)
	}
	if _, err := eng.Fsck(); err != nil {
		t.Fatalf("Fsck after packfile GC: %v", err)
	}
}

func TestUndoDeletesCreatedFileAndPrunesEmptyDirs(t *testing.T) {
	dir := t.TempDir()
	_ = os.WriteFile(filepath.Join(dir, "keep.txt"), []byte("keep\n"), 0o644)

	eng := NewEngine(dir)
	if err := eng.Init(); err != nil {
		t.Fatal(err)
	}

	nested := filepath.Join(dir, "nested", "sub", "created.txt")
	_ = os.MkdirAll(filepath.Dir(nested), 0o755)
	_ = os.WriteFile(nested, []byte("hello\n"), 0o644)
	rec2, err := eng.RecordStep("agent", "Write", "nested/sub/created.txt", types.DecisionAllowed, "", "")
	if err != nil {
		t.Fatal(err)
	}

	if err := eng.UndoWithOptions(fmt.Sprintf("%d", rec2.StepID), nil, nil, false); err != nil {
		t.Fatalf("Undo: %v", err)
	}
	if _, err := os.Stat(nested); !os.IsNotExist(err) {
		t.Fatalf("expected created file to be deleted (not 0-byte ghost), stat err=%v", err)
	}
	if _, err := os.Stat(filepath.Join(dir, "nested")); !os.IsNotExist(err) {
		t.Fatalf("expected empty parent directory pruned, stat err=%v", err)
	}
}
