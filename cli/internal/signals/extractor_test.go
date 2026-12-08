package signals

import (
	"os"
	"path/filepath"
	"testing"

	"wineguard/cli/pkg/types"
)

func TestExtractFileSignalsTraversal(t *testing.T) {
	dir := t.TempDir()
	_ = os.MkdirAll(filepath.Join(dir, "src"), 0o755)
	_ = os.WriteFile(filepath.Join(dir, ".env"), []byte("KEY=1"), 0o644)

	sig := ExtractFileSignals(dir, "Read", types.CategoryRead, "src/../.env", 1, false)
	if sig.FileRelPath != ".env" {
		t.Fatalf("expected canonical rel_path '.env', got %q", sig.FileRelPath)
	}
	if sig.FileOutsideWorkspace {
		t.Fatalf("expected inside workspace")
	}

	outside := ExtractFileSignals(dir, "Read", types.CategoryRead, "../../etc/passwd", 1, false)
	if !outside.FileOutsideWorkspace {
		t.Fatalf("expected FileOutsideWorkspace=true for ../../etc/passwd")
	}
}
