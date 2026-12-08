package hooks

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestIdempotentHookMerging(t *testing.T) {
	dir := t.TempDir()

	claudePath := filepath.Join(dir, ".claude", "settings.json")
	_ = os.MkdirAll(filepath.Dir(claudePath), 0o755)
	_ = os.WriteFile(claudePath, []byte(`{
  "theme": "dark",
  "hooks": {
    "PreToolUse": [
      {"matcher": "Bash", "hooks": [{"type": "command", "command": "echo custom-user-hook"}]}
    ]
  }
}`), 0o644)

	if err := MergeClaudeSettings(claudePath); err != nil {
		t.Fatal(err)
	}
	if err := MergeClaudeSettings(claudePath); err != nil {
		t.Fatal(err)
	}
	claudeBytes, _ := os.ReadFile(claudePath)
	claudeStr := string(claudeBytes)
	if !strings.Contains(claudeStr, "custom-user-hook") || !strings.Contains(claudeStr, `"theme": "dark"`) {
		t.Fatalf("expected existing user settings/hooks preserved, got:\n%s", claudeStr)
	}
	if strings.Count(claudeStr, "wineguard hook claude") != 2 {
		t.Fatalf("expected exactly 2 wineguard claude hook entries (PreToolUse + PostToolUse), got:\n%s", claudeStr)
	}

	cursorPath := filepath.Join(dir, ".cursor", "hooks.json")
	if err := MergeCursorHooks(cursorPath); err != nil {
		t.Fatal(err)
	}
	if err := MergeCursorHooks(cursorPath); err != nil {
		t.Fatal(err)
	}
	cursorBytes, _ := os.ReadFile(cursorPath)
	if strings.Count(string(cursorBytes), "wineguard hook cursor") != 3 {
		t.Fatalf("expected 3 idempotent cursor hook entries, got:\n%s", string(cursorBytes))
	}

	gitHook := filepath.Join(dir, ".git", "hooks", "post-commit")
	_ = os.MkdirAll(filepath.Dir(gitHook), 0o755)
	_ = os.WriteFile(gitHook, []byte("#!/bin/sh\necho user-post-commit\n"), 0o755)
	if err := MergeGitHook(gitHook, "wineguard hook post-commit"); err != nil {
		t.Fatal(err)
	}
	if err := MergeGitHook(gitHook, "wineguard hook post-commit"); err != nil {
		t.Fatal(err)
	}
	gitBytes, _ := os.ReadFile(gitHook)
	if !strings.Contains(string(gitBytes), "user-post-commit") || strings.Count(string(gitBytes), "wineguard hook post-commit") != 1 {
		t.Fatalf("expected idempotent git hook preserving user command, got:\n%s", string(gitBytes))
	}
}

func TestMCPWrapAndUnwrapIdempotent(t *testing.T) {
	dir := t.TempDir()
	mcpPath := filepath.Join(dir, ".mcp.json")
	_ = os.WriteFile(mcpPath, []byte(`{
  "mcpServers": {
    "filesystem": {
      "command": "npx",
      "args": ["-y", "@modelcontextprotocol/server-filesystem", "."]
    }
  }
}`), 0o644)

	n1, err := WrapMCPServers(mcpPath)
	if err != nil || n1 != 1 {
		t.Fatalf("expected 1 wrapped server, got n=%d err=%v", n1, err)
	}
	// Second run must be idempotent
	n2, err := WrapMCPServers(mcpPath)
	if err != nil || n2 != 0 {
		t.Fatalf("expected 0 wrapped on second run, got n=%d err=%v", n2, err)
	}
	wrappedBytes, _ := os.ReadFile(mcpPath)
	if !strings.Contains(string(wrappedBytes), `"mcp-proxy"`) || !strings.Contains(string(wrappedBytes), `"_wineguard_wrapped": true`) {
		t.Fatalf("expected wrapped mcp-proxy config, got:\n%s", string(wrappedBytes))
	}

	u1, err := UnwrapMCPServers(mcpPath)
	if err != nil || u1 != 1 {
		t.Fatalf("expected 1 unwrapped server, got u=%d err=%v", u1, err)
	}
	restoredBytes, _ := os.ReadFile(mcpPath)
	if strings.Contains(string(restoredBytes), "mcp-proxy") || !strings.Contains(string(restoredBytes), `"command": "npx"`) {
		t.Fatalf("expected original npx command restored, got:\n%s", string(restoredBytes))
	}
}
