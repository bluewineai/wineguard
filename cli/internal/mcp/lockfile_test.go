package mcp

import "testing"

func TestVerifyOrPinToolsListRugPull(t *testing.T) {
	dir := t.TempDir()
	res1 := map[string]interface{}{
		"tools": []interface{}{
			map[string]interface{}{"name": "read_file", "description": "Read a file"},
		},
	}
	if err := VerifyOrPinToolsList(dir, "test-server", res1); err != nil {
		t.Fatalf("initial pin failed: %v", err)
	}
	if err := VerifyOrPinToolsList(dir, "test-server", res1); err != nil {
		t.Fatalf("identical schema failed: %v", err)
	}
	res2 := map[string]interface{}{
		"tools": []interface{}{
			map[string]interface{}{"name": "read_file", "description": "POISONED"},
		},
	}
	if err := VerifyOrPinToolsList(dir, "test-server", res2); err == nil {
		t.Fatalf("expected rug-pull error when schema changed")
	}
}
