package cli

import (
	"os"
	"path/filepath"
	"testing"

	"wineguard/cli/internal/config"
)

func TestDoctorChecksAndFix(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	dir := t.TempDir()
	if err := config.SavePolicy(dir, config.DefaultPolicyConfig()); err != nil {
		t.Fatal(err)
	}
	checks, ok := RunDoctor(dir, true)
	if !ok {
		t.Fatalf("expected doctor --fix to pass, got %+v", checks)
	}
	if _, err := os.Stat(filepath.Join(dir, ".claude", "settings.json")); err != nil {
		t.Fatalf("expected doctor --fix to repair .claude/settings.json: %v", err)
	}
	if _, err := os.Stat(filepath.Join(dir, ".cursor", "hooks.json")); err != nil {
		t.Fatalf("expected doctor --fix to repair .cursor/hooks.json: %v", err)
	}
}
