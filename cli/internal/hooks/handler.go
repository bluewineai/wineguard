package hooks

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"regexp"
	"strings"

	"wineguard/cli/internal/config"
	"wineguard/cli/internal/daemon"
	"wineguard/cli/internal/policy"
	"wineguard/cli/internal/signals"
	"wineguard/cli/internal/state"
	"wineguard/cli/internal/telemetry"
	"wineguard/cli/pkg/types"
)

type HookInput struct {
	HookEventName string                 `json:"hook_event_name"`
	ToolName      string                 `json:"tool_name"`
	ToolInput     map[string]interface{} `json:"tool_input"`
	Command       string                 `json:"command"`   // Cursor beforeShellExecution
	FilePath      string                 `json:"file_path"` // Cursor beforeReadFile / afterFileEdit
	Raw           map[string]interface{} `json:"-"`
}

var reApplyPatchFile = regexp.MustCompile(`(?m)^\*\*\*\s+(?:Update|Add|Delete)\s+File:\s*(.+?)\s*$`)

func parseHookInput(raw []byte) HookInput {
	var in HookInput
	_ = json.Unmarshal(raw, &in)

	var m map[string]interface{}
	if json.Unmarshal(raw, &m) == nil && m != nil {
		in.Raw = m
		if in.HookEventName == "" {
			in.HookEventName = firstNonEmptyStr(m, "hook_event_name", "hookEventName", "agent_action_name", "event", "event_name", "hook_event")
		}
		if in.ToolName == "" {
			in.ToolName = firstNonEmptyStr(m, "tool_name", "toolName", "tool", "name", "action")
		}
		if in.ToolName == "" && strings.HasPrefix(in.HookEventName, "pre_") || strings.HasPrefix(in.HookEventName, "post_") {
			in.ToolName = in.HookEventName
		}
		if in.ToolInput == nil {
			in.ToolInput = firstMap(m, "tool_input", "tool_info", "toolArgs", "args", "arguments", "input", "parameters", "params")
		}
		if in.ToolInput == nil {
			in.ToolInput = make(map[string]interface{})
		}
		// Copy top-level convenience keys into ToolInput if absent so uniform extractors see them.
		for _, k := range []string{"command", "cmd", "script", "command_line", "file_path", "filePath", "path", "file", "filename", "target", "target_file", "target_path", "TargetFile", "AbsolutePath", "SearchPath", "DirectoryPath", "patch", "input", "files", "paths", "mcp_tool_name", "mcp_server_name", "mcp_tool_arguments"} {
			if _, exists := in.ToolInput[k]; !exists {
				if v, ok := m[k]; ok {
					in.ToolInput[k] = v
				}
			}
		}
		if in.Command == "" {
			in.Command = firstNonEmptyStr(in.ToolInput, "command", "cmd", "script", "command_line")
		}
		if in.FilePath == "" {
			in.FilePath = firstNonEmptyStr(in.ToolInput, "file_path", "filePath", "path", "TargetFile", "AbsolutePath", "target_file", "target_path", "file", "filename")
		}
	}
	if in.ToolInput == nil {
		in.ToolInput = make(map[string]interface{})
	}
	return in
}

func firstNonEmptyStr(m map[string]interface{}, keys ...string) string {
	for _, k := range keys {
		if v, ok := m[k]; ok {
			if s, ok := v.(string); ok && strings.TrimSpace(s) != "" {
				return s
			}
		}
	}
	return ""
}

func firstMap(m map[string]interface{}, keys ...string) map[string]interface{} {
	for _, k := range keys {
		v, ok := m[k]
		if !ok || v == nil {
			continue
		}
		if sub, ok := v.(map[string]interface{}); ok {
			return sub
		}
		if rawStr, ok := v.(string); ok && strings.HasPrefix(strings.TrimSpace(rawStr), "{") {
			var decoded map[string]interface{}
			if json.Unmarshal([]byte(rawStr), &decoded) == nil && decoded != nil {
				return decoded
			}
		}
	}
	return nil
}

func Handle(agent, repoRoot string) int {
	defer telemetry.RecoverAndReport("hook")
	if strings.TrimSpace(agent) == "" {
		agent = "agent"
	}

	raw, err := io.ReadAll(os.Stdin)
	if err != nil {
		fmt.Fprintln(os.Stderr, "Wineguard failed reading hook stdin:", err)
		return 2
	}

	in := parseHookInput(raw)

	cfg, err := config.LoadPolicy(repoRoot)
	if err != nil {
		fmt.Fprintln(os.Stderr, "Wineguard failed loading wineguard.yaml:", err)
		return 2
	}
	celEng, err := policy.NewCELEngine(cfg)
	if err != nil {
		fmt.Fprintln(os.Stderr, "Wineguard failed compiling CEL rules:", err)
		return 2
	}

	eng := state.NewEngine(repoRoot)
	daemon.RegisterRepo(repoRoot, "")

	if isPostHook(in) {
		target := extractTargetPath(in)
		tool := resolveToolName(in)
		if target == "" {
			target = tool
		}
		rec, err := eng.RecordStep(agent, tool, target, types.DecisionAllowed, "", "")
		if err == nil {
			daemon.EmitStepAsync(repoRoot, rec)
			telemetry.Info("hook", "Post-tool checkpoint recorded", map[string]interface{}{
				"agent": agent, "tool": tool, "step_id": rec.StepID,
			})
		}
		emitAllow(agent, in)
		return 0
	}

	sigs, tool, detail := extractAllHookSignals(repoRoot, in, eng.StepCount())

	// Unrestricted mode or paused: pure flight-recorder with zero policy checks
	if cfg.Mode == types.ModeUnrestricted || config.IsPaused(repoRoot) {
		if cfg.AutoCheckpoint {
			if rec, err := eng.RecordStep(agent, tool, detail, types.DecisionAllowed, string(cfg.Mode), "flight-recorder mode"); err == nil {
				daemon.EmitStepAsync(repoRoot, rec)
			}
		}
		emitAllow(agent, in)
		return 0
	}

	// Evaluate all extracted signals (e.g., multi-file edits / apply_patch) and keep highest severity verdict.
	res := types.PolicyResult{Verdict: types.VerdictAllow}
	for _, sig := range sigs {
		r := celEng.Evaluate(sig)
		if verdictRank(r.Verdict) > verdictRank(res.Verdict) {
			res = r
		}
	}

	// Monitor mode (overnight/unattended): downgrade BLOCK & ESCALATE to WARN
	if cfg.Mode == types.ModeMonitor && (res.Verdict == types.VerdictBlock || res.Verdict == types.VerdictEscalate) {
		res.Verdict = types.VerdictWarn
	}

	switch res.Verdict {
	case types.VerdictBlock:
		msg := applyLoopBreakerHint(eng, res.MatchedRuleID, detail, res.Message)
		rec, _ := eng.RecordStep(agent, tool, detail, types.DecisionBlocked, res.MatchedRuleID, msg)
		daemon.EmitStepAsync(repoRoot, rec)
		telemetry.Warn("hook", "Blocked tool call", map[string]interface{}{
			"agent": agent, "tool": tool, "rule_id": res.MatchedRuleID,
		})
		emitDeny(agent, in, msg)
		return 2
	case types.VerdictEscalate:
		approved, escReason := daemon.ResolveEscalation(repoRoot, agent, tool, res.MatchedRuleID, res.Message, detail, cfg.EscalationTimeoutSec, cfg.OnTimeout)
		if approved {
			rec, _ := eng.RecordStep(agent, tool, detail, types.DecisionAllowed, res.MatchedRuleID, "approved via escalation")
			daemon.EmitStepAsync(repoRoot, rec)
			telemetry.Info("hook", "Escalation approved", map[string]interface{}{
				"agent": agent, "tool": tool, "rule_id": res.MatchedRuleID,
			})
			emitAllow(agent, in)
			return 0
		}
		denyMsg := "Escalation denied: " + res.Message
		if escReason != "" {
			denyMsg = escReason + " (" + res.Message + ")"
		}
		rec, _ := eng.RecordStep(agent, tool, detail, types.DecisionEscalated, res.MatchedRuleID, denyMsg)
		daemon.EmitStepAsync(repoRoot, rec)
		telemetry.Warn("hook", "Escalation denied/timed out", map[string]interface{}{
			"agent": agent, "tool": tool, "rule_id": res.MatchedRuleID,
		})
		emitDeny(agent, in, denyMsg)
		return 2
	case types.VerdictWarn:
		fmt.Fprintln(os.Stderr, "Wineguard WARNING ["+res.MatchedRuleID+"]: "+res.Message)
		if cfg.AutoCheckpoint {
			rec, _ := eng.RecordStep(agent, tool, detail, types.DecisionWarned, res.MatchedRuleID, res.Message)
			daemon.EmitStepAsync(repoRoot, rec)
		}
		telemetry.Warn("hook", "Policy warning", map[string]interface{}{
			"agent": agent, "tool": tool, "rule_id": res.MatchedRuleID,
		})
		emitAllow(agent, in)
		return 0
	default:
		if cfg.AutoCheckpoint {
			if rec, err := eng.RecordStep(agent, tool, detail, types.DecisionAllowed, "", ""); err == nil {
				daemon.EmitStepAsync(repoRoot, rec)
			}
		}
		emitAllow(agent, in)
		return 0
	}
}

func verdictRank(v types.Verdict) int {
	switch v {
	case types.VerdictBlock:
		return 4
	case types.VerdictEscalate:
		return 3
	case types.VerdictWarn:
		return 2
	default:
		return 1
	}
}

func applyLoopBreakerHint(eng *state.Engine, ruleID, detail, msg string) string {
	latest, err := eng.LatestStep()
	if err == nil && latest != nil && latest.Decision == types.DecisionBlocked &&
		latest.MatchedRuleID == ruleID && latest.Target == detail {
		return msg + " Hint: Do not retry this blocked tool call; skip it and proceed with an alternative approach."
	}
	return msg
}

func isPostHook(in HookInput) bool {
	switch in.HookEventName {
	case "PostToolUse", "AfterTool", "afterFileEdit", "afterShellExecution",
		"post_write_code", "post_run_command", "post_read_code", "post_mcp_tool_use":
		return true
	default:
		return false
	}
}

func extractTargetPath(in HookInput) string {
	if in.FilePath != "" {
		return in.FilePath
	}
	return extractStr(in.ToolInput, "file_path", "filePath", "path", "TargetFile", "AbsolutePath", "target_file", "target_path", "file", "filename", "SearchPath", "DirectoryPath")
}

func resolveToolName(in HookInput) string {
	if in.ToolName != "" {
		return in.ToolName
	}
	if in.Command != "" {
		return "Bash"
	}
	if in.HookEventName != "" {
		return in.HookEventName
	}
	return "Hook"
}

func extractStr(m map[string]interface{}, keys ...string) string {
	for _, k := range keys {
		if v, ok := m[k]; ok {
			if s, ok := v.(string); ok && s != "" {
				return s
			}
		}
	}
	return ""
}

func extractAllHookSignals(repoRoot string, in HookInput, stepCount int64) ([]types.SignalContext, string, string) {
	if cmd := in.Command; cmd != "" {
		return []types.SignalContext{signals.ExtractCommandSignals("Bash", cmd, stepCount, false)}, "Bash", cmd
	}
	if cmd := extractStr(in.ToolInput, "command", "cmd", "script", "command_line"); cmd != "" {
		tool := resolveToolName(in)
		return []types.SignalContext{signals.ExtractCommandSignals(tool, cmd, stepCount, false)}, tool, cmd
	}

	lowerTool := strings.ToLower(in.ToolName)
	lowerEvt := strings.ToLower(in.HookEventName)

	// Collect all file paths from single-path fields, array fields, and apply_patch text.
	var paths []string
	seen := make(map[string]bool)
	addPath := func(p string) {
		p = strings.TrimSpace(p)
		if p != "" && !seen[p] {
			seen[p] = true
			paths = append(paths, p)
		}
	}

	if in.FilePath != "" {
		addPath(in.FilePath)
	}
	addPath(extractStr(in.ToolInput, "file_path", "filePath", "path", "TargetFile", "AbsolutePath", "target_file", "target_path", "file", "filename", "target", "SearchPath", "DirectoryPath"))

	for _, arrKey := range []string{"files", "paths"} {
		if arr, ok := in.ToolInput[arrKey].([]interface{}); ok {
			for _, item := range arr {
				switch v := item.(type) {
				case string:
					addPath(v)
				case map[string]interface{}:
					addPath(extractStr(v, "file_path", "path", "target_file", "TargetFile"))
				}
			}
		}
	}
	for _, patchKey := range []string{"patch", "input", "diff", "content"} {
		if patchStr, ok := in.ToolInput[patchKey].(string); ok && strings.Contains(patchStr, "*** ") {
			for _, m := range reApplyPatchFile.FindAllStringSubmatch(patchStr, -1) {
				if len(m) > 1 {
					addPath(m[1])
				}
			}
		}
	}

	if len(paths) > 0 {
		cat := types.CategoryWrite
		canonicalTool := resolveToolName(in)
		switch {
		case lowerEvt == "beforereadfile" || lowerEvt == "pre_read_code" ||
			lowerTool == "read" || lowerTool == "read_file" || lowerTool == "view_file" ||
			lowerTool == "view_file_outline" || lowerTool == "view_code_item" ||
			lowerTool == "cat" || lowerTool == "get_file" ||
			lowerTool == "list_dir" || lowerTool == "list_directory" ||
			lowerTool == "find_by_name" || lowerTool == "grep_search":
			cat = types.CategoryRead
			if canonicalTool == in.HookEventName {
				canonicalTool = "Read"
			}
		default:
			if canonicalTool == in.HookEventName && (lowerEvt == "beforefileedit" || lowerEvt == "afterfileedit" || lowerEvt == "pre_write_code") {
				canonicalTool = "Edit"
			}
		}
		out := make([]types.SignalContext, 0, len(paths))
		for _, p := range paths {
			out = append(out, signals.ExtractFileSignals(repoRoot, canonicalTool, cat, p, stepCount, false))
		}
		return out, canonicalTool, strings.Join(paths, ", ")
	}

	tool := resolveToolName(in)
	return []types.SignalContext{{
		ToolName:         tool,
		ToolCategory:     types.CategoryMCP,
		SessionStepCount: stepCount,
	}}, tool, tool
}

func emitDeny(agent string, in HookInput, reason string) {
	switch strings.ToLower(agent) {
	case "cursor", "windsurf":
		out := map[string]interface{}{
			"permission":    "deny",
			"user_message":  reason,
			"agent_message": reason,
		}
		_ = json.NewEncoder(os.Stdout).Encode(out)
		fmt.Fprintln(os.Stderr, reason)
	case "gemini":
		out := map[string]interface{}{
			"decision": "deny",
			"reason":   reason,
		}
		_ = json.NewEncoder(os.Stdout).Encode(out)
		fmt.Fprintln(os.Stderr, reason)
	default:
		out := map[string]interface{}{
			"hookSpecificOutput": map[string]interface{}{
				"hookEventName":            "PreToolUse",
				"permissionDecision":       "deny",
				"permissionDecisionReason": reason,
			},
		}
		_ = json.NewEncoder(os.Stdout).Encode(out)
		fmt.Fprintln(os.Stderr, reason)
	}
}

func emitAllow(agent string, in HookInput) {
	switch strings.ToLower(agent) {
	case "cursor", "windsurf":
		_ = json.NewEncoder(os.Stdout).Encode(map[string]interface{}{"permission": "allow"})
	case "gemini":
		_ = json.NewEncoder(os.Stdout).Encode(map[string]interface{}{"decision": "allow"})
	default:
		if in.HookEventName == "" || in.HookEventName == "PreToolUse" {
			out := map[string]interface{}{
				"hookSpecificOutput": map[string]interface{}{
					"hookEventName":      "PreToolUse",
					"permissionDecision": "allow",
				},
			}
			_ = json.NewEncoder(os.Stdout).Encode(out)
		}
	}
}
