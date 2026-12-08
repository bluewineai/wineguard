package state

import (
	"os"
	"path/filepath"
	"testing"

	"wineguard/cli/pkg/types"
)

func TestShadowInitCheckpointRewindAndBranch(t *testing.T) {
	dir := t.TempDir()
	appPath := filepath.Join(dir, "app.go")
	_ = os.WriteFile(appPath, []byte("package main\n"), 0o644)

	eng := NewEngine(dir)
	if err := eng.Init(); err != nil {
		t.Fatalf("init: %v", err)
	}

	_ = os.WriteFile(appPath, []byte("package main\nfunc v2() {}\n"), 0o644)
	rec, err := eng.RecordStep("claude", "Edit", "app.go", types.DecisionAllowed, "", "")
	if err != nil || rec.StepID != 2 {
		t.Fatalf("expected step 2, got %+v err=%v", rec, err)
	}

	if err := eng.Rewind("1"); err != nil {
		t.Fatalf("rewind: %v", err)
	}
	data, _ := os.ReadFile(appPath)
	if string(data) != "package main\n" {
		t.Fatalf("expected rewound app.go, got %q", string(data))
	}

	if err := eng.Fork("exp", ""); err != nil {
		t.Fatalf("fork: %v", err)
	}
	if _, err := eng.Status(); err != nil {
		t.Fatalf("status: %v", err)
	}
}

func TestThreeWayCommutativeUndo(t *testing.T) {
	dir := t.TempDir()
	appPath := filepath.Join(dir, "app.ts")
	_ = os.WriteFile(appPath, []byte("line1\nline2\nline3\nline4\nline5\nline6\nline7\nline8\n"), 0o644)

	eng := NewEngine(dir)
	if err := eng.Init(); err != nil {
		t.Fatalf("init: %v", err)
	}

	// Step 2: edit top (line1 -> line1_step2)
	_ = os.WriteFile(appPath, []byte("line1_step2\nline2\nline3\nline4\nline5\nline6\nline7\nline8\n"), 0o644)
	s2, err := eng.RecordStep("claude", "Edit", "app.ts", types.DecisionAllowed, "", "")
	if err != nil {
		t.Fatalf("step2: %v", err)
	}

	// Step 3: edit bottom (line8 -> line8_step3)
	_ = os.WriteFile(appPath, []byte("line1_step2\nline2\nline3\nline4\nline5\nline6\nline7\nline8_step3\n"), 0o644)
	if _, err := eng.RecordStep("claude", "Edit", "app.ts", types.DecisionAllowed, "", ""); err != nil {
		t.Fatalf("step3: %v", err)
	}

	// Undo Step 2 -> line1 should revert to line1, while line8_step3 remains intact!
	if err := eng.Undo(s2.StepID, nil); err != nil {
		t.Fatalf("undo step2: %v", err)
	}
	got, _ := os.ReadFile(appPath)
	want := "line1\nline2\nline3\nline4\nline5\nline6\nline7\nline8_step3\n"
	if string(got) != want {
		t.Fatalf("3-way undo mismatch:\ngot:\n%s\nwant:\n%s", string(got), want)
	}
}
