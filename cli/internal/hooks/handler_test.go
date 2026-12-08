package hooks

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"wineguard/cli/internal/config"
	"wineguard/cli/internal/daemon"
	"wineguard/cli/pkg/types"
)

func TestUniversalAgentSignalExtraction(t *testing.T) {
	dir := t.TempDir()

	cases := []struct {
		name      string
		payload   string
		wantCat   types.ToolCategory
		wantPaths []string
		wantCmd   string
	}{
		{
			name:    "claude read .env",
			payload: `{"hook_event_name":"PreToolUse","tool_name":"Read","tool_input":{"file_path":".env"}}`,
			wantCat: types.CategoryRead, wantPaths: []string{".env"},
		},
		{
			name:    "windsurf pre_write_code",
			payload: `{"agent_action_name":"pre_write_code","tool_info":{"file_path":".env"}}`,
			wantCat: types.CategoryWrite, wantPaths: []string{".env"},
		},
		{
			name:    "windsurf pre_run_command",
			payload: `{"agent_action_name":"pre_run_command","tool_info":{"command_line":"rm -rf src/"}}`,
			wantCat: types.CategoryShell, wantCmd: "rm -rf src/",
		},
		{
			name:    "gemini write_file",
			payload: `{"hook_event_name":"BeforeTool","tool_name":"write_file","tool_input":{"file_path":".env"}}`,
			wantCat: types.CategoryWrite, wantPaths: []string{".env"},
		},
		{
			name:    "copilot stringified toolArgs",
			payload: `{"hookEventName":"PreToolUse","toolName":"bash","toolArgs":"{\"command\":\"cat .env\"}"}`,
			wantCat: types.CategoryShell, wantCmd: "cat .env",
		},
		{
			name:    "codex apply_patch multi-file",
			payload: `{"tool":"apply_patch","input":"*** Begin Patch\n*** Update File: src/a.js\n+1\n*** Update File: .env\n+SECRET=1\n*** End Patch"}`,
			wantCat: types.CategoryWrite, wantPaths: []string{"src/a.js", ".env"},
		},
		{
			name:    "generic replace_file_content TargetFile",
			payload: `{"tool_name":"replace_file_content","tool_input":{"TargetFile":"../../.ssh/id_rsa"}}`,
			wantCat: types.CategoryWrite, wantPaths: []string{"../../.ssh/id_rsa"},
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			in := parseHookInput([]byte(tc.payload))
			sigs, _, _ := extractAllHookSignals(dir, in, 1)
			if len(sigs) == 0 {
				t.Fatalf("expected at least 1 signal")
			}
			last := sigs[len(sigs)-1]
			if last.ToolCategory != tc.wantCat {
				t.Fatalf("expected category %s, got %s", tc.wantCat, last.ToolCategory)
			}
			if tc.wantCmd != "" && last.CmdRaw != tc.wantCmd {
				t.Fatalf("expected cmd %q, got %q", tc.wantCmd, last.CmdRaw)
			}
			if len(tc.wantPaths) > 0 && len(sigs) != len(tc.wantPaths) {
				t.Fatalf("expected %d path signals, got %d", len(tc.wantPaths), len(sigs))
			}
		})
	}
}

func TestEscalationHoldsPendingFileAndUnblocksOnDecision(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	t.Setenv("WINEGUARD_NO_OS_PROMPT", "1")

	dir := t.TempDir()
	cfg := config.DefaultPolicyConfig()
	cfg.EscalationTimeoutSec = 5
	cfg.Rules = append([]types.CELRule{{
		ID:     "confirm-deploy",
		Match:  `tool.category == "write" && file.path == "deploy.sh"`,
		Action: types.VerdictEscalate,
		Reason: "Confirm deploy.sh edit",
	}}, cfg.Rules...)

	// Channel to run ResolveEscalation (simulates held hook/MCP/run)
	type resPair struct {
		approved bool
		reason   string
	}
	doneCh := make(chan resPair, 1)
	go func() {
		ok, r := daemon.ResolveEscalation(dir, "codex", "write_file", "confirm-deploy", "Confirm deploy.sh edit", "deploy.sh", 5, "deny")
		doneCh <- resPair{ok, r}
	}()

	// Wait up to 2s for pending_escalation.json to appear while agent is on hold
	var pending daemon.PendingEscalation
	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		raw, err := os.ReadFile(daemon.PendingEscalationPath())
		if err == nil && json.Unmarshal(raw, &pending) == nil && pending.ID != "" {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	if pending.Target != "deploy.sh" || pending.Agent != "codex" {
		t.Fatalf("expected pending_escalation.json for codex deploy.sh, got %+v", pending)
	}

	// Ensure agent is still held before approve arrives
	select {
	case early := <-doneCh:
		t.Fatalf("expected agent to remain held until approval, finished early: %+v", early)
	case <-time.After(60 * time.Millisecond):
	}

	if err := daemon.SendLocalEscalationDecision(true); err != nil {
		t.Fatalf("SendLocalEscalationDecision(true): %v", err)
	}

	got := <-doneCh
	if !got.approved {
		t.Fatalf("expected approved=true, got false (%s)", got.reason)
	}
	if _, err := os.Stat(daemon.PendingEscalationPath()); !os.IsNotExist(err) {
		t.Fatalf("expected pending_escalation.json cleaned up after approval")
	}

	// Also test Windsurf & Gemini setup merge/unmerge helpers
	wsPath := filepath.Join(dir, ".windsurf", "hooks.json")
	gemPath := filepath.Join(dir, ".gemini", "settings.json")
	if err := MergeWindsurfHooks(wsPath); err != nil {
		t.Fatal(err)
	}
	if err := MergeGeminiSettings(gemPath); err != nil {
		t.Fatal(err)
	}
	wsRaw, _ := os.ReadFile(wsPath)
	gemRaw, _ := os.ReadFile(gemPath)
	if !strings.Contains(string(wsRaw), "wineguard hook windsurf") || !strings.Contains(string(gemRaw), "wineguard hook gemini") {
		t.Fatalf("expected windsurf and gemini hooks written")
	}
	if err := UnmergeWindsurfHooks(wsPath); err != nil {
		t.Fatal(err)
	}
	if err := UnmergeGeminiSettings(gemPath); err != nil {
		t.Fatal(err)
	}
	wsAfter, _ := os.ReadFile(wsPath)
	gemAfter, _ := os.ReadFile(gemPath)
	if strings.Contains(string(wsAfter), "wineguard hook") || strings.Contains(string(gemAfter), "wineguard hook") {
		t.Fatalf("expected windsurf and gemini hooks cleanly removed")
	}
}
