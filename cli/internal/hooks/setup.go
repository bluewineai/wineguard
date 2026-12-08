package hooks

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
)

// MergeClaudeSettings idempotently merges Wineguard hooks into .claude/settings.json
// without overwriting existing user hooks or unrelated settings.
func MergeClaudeSettings(path string) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	root := make(map[string]any)
	if raw, err := os.ReadFile(path); err == nil && len(strings.TrimSpace(string(raw))) > 0 {
		_ = json.Unmarshal(raw, &root)
	}
	hooksMap, ok := root["hooks"].(map[string]any)
	if !ok || hooksMap == nil {
		hooksMap = make(map[string]any)
	}

	ensureHook := func(event, matcher string) {
		var list []any
		if existing, ok := hooksMap[event].([]any); ok {
			list = existing
		}
		for _, item := range list {
			b, _ := json.Marshal(item)
			if strings.Contains(string(b), "wineguard hook claude") {
				hooksMap[event] = list
				return
			}
		}
		list = append(list, map[string]any{
			"matcher": matcher,
			"hooks": []any{
				map[string]any{
					"type":    "command",
					"command": "wineguard hook claude",
				},
			},
		})
		hooksMap[event] = list
	}

	ensureHook("PreToolUse", ".*")
	ensureHook("PostToolUse", "Edit|Write|MultiEdit")
	root["hooks"] = hooksMap

	out, err := json.MarshalIndent(root, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, append(out, '\n'), 0o644)
}

// MergeCursorHooks idempotently merges Wineguard hooks into .cursor/hooks.json
// while preserving any existing Cursor hooks.
func MergeCursorHooks(path string) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	root := make(map[string]any)
	if raw, err := os.ReadFile(path); err == nil && len(strings.TrimSpace(string(raw))) > 0 {
		_ = json.Unmarshal(raw, &root)
	}
	if _, hasVer := root["version"]; !hasVer {
		root["version"] = 1
	}
	hooksMap, ok := root["hooks"].(map[string]any)
	if !ok || hooksMap == nil {
		hooksMap = make(map[string]any)
	}

	ensureCursorHook := func(event string, failClosed bool) {
		var list []any
		if existing, ok := hooksMap[event].([]any); ok {
			list = existing
		}
		for _, item := range list {
			b, _ := json.Marshal(item)
			if strings.Contains(string(b), "wineguard hook cursor") {
				hooksMap[event] = list
				return
			}
		}
		entry := map[string]any{"command": "wineguard hook cursor"}
		if failClosed {
			entry["failClosed"] = true
		}
		list = append(list, entry)
		hooksMap[event] = list
	}

	ensureCursorHook("beforeShellExecution", true)
	ensureCursorHook("beforeReadFile", true)
	ensureCursorHook("afterFileEdit", false)
	root["hooks"] = hooksMap

	out, err := json.MarshalIndent(root, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, append(out, '\n'), 0o644)
}

// MergeGitHook idempotently appends a Wineguard hook command to a Git hook script
// while preserving existing commands.
func MergeGitHook(path, cmdLine string) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	content := "#!/bin/sh\n"
	if raw, err := os.ReadFile(path); err == nil && len(raw) > 0 {
		content = string(raw)
	}
	if !strings.Contains(content, cmdLine) {
		if !strings.HasSuffix(content, "\n") {
			content += "\n"
		}
		content += cmdLine + "\n"
	}
	return os.WriteFile(path, []byte(content), 0o755)
}

// WrapMCPServers idempotently wraps mcpServers entries in .mcp.json, .claude/settings.json,
// or .cursor/mcp.json with `wineguard mcp-proxy -- <orig_cmd> <args...>`.
func WrapMCPServers(path string) (int, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return 0, nil
		}
		return 0, err
	}
	if len(strings.TrimSpace(string(raw))) == 0 {
		return 0, nil
	}
	var root map[string]any
	if err := json.Unmarshal(raw, &root); err != nil {
		return 0, err
	}
	servers, ok := root["mcpServers"].(map[string]any)
	if !ok || len(servers) == 0 {
		return 0, nil
	}

	wrappedCount := 0
	for name, val := range servers {
		srv, ok := val.(map[string]any)
		if !ok {
			continue
		}
		if w, _ := srv["_wineguard_wrapped"].(bool); w {
			continue
		}
		origCmd, _ := srv["command"].(string)
		if origCmd == "" || origCmd == "wineguard" || filepath.Base(origCmd) == "wineguard" {
			continue
		}
		var origArgs []any
		if a, ok := srv["args"].([]any); ok {
			origArgs = append(origArgs, a...)
		}

		srv["_wineguard_wrapped"] = true
		srv["_wineguard_orig_command"] = origCmd
		srv["_wineguard_orig_args"] = origArgs

		newArgs := []any{"mcp-proxy", "--", origCmd}
		newArgs = append(newArgs, origArgs...)
		srv["command"] = "wineguard"
		srv["args"] = newArgs
		servers[name] = srv
		wrappedCount++
	}

	if wrappedCount == 0 {
		return 0, nil
	}
	root["mcpServers"] = servers
	out, err := json.MarshalIndent(root, "", "  ")
	if err != nil {
		return 0, err
	}
	return wrappedCount, os.WriteFile(path, append(out, '\n'), 0o644)
}

// UnwrapMCPServers restores original mcpServers commands wrapped by WrapMCPServers.
func UnwrapMCPServers(path string) (int, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return 0, nil
		}
		return 0, err
	}
	var root map[string]any
	if err := json.Unmarshal(raw, &root); err != nil {
		return 0, err
	}
	servers, ok := root["mcpServers"].(map[string]any)
	if !ok || len(servers) == 0 {
		return 0, nil
	}

	unwrapped := 0
	for name, val := range servers {
		srv, ok := val.(map[string]any)
		if !ok {
			continue
		}
		if w, _ := srv["_wineguard_wrapped"].(bool); !w {
			continue
		}
		origCmd, _ := srv["_wineguard_orig_command"].(string)
		if origCmd != "" {
			srv["command"] = origCmd
		}
		if origArgs, ok := srv["_wineguard_orig_args"].([]any); ok {
			srv["args"] = origArgs
		} else {
			delete(srv, "args")
		}
		delete(srv, "_wineguard_wrapped")
		delete(srv, "_wineguard_orig_command")
		delete(srv, "_wineguard_orig_args")
		servers[name] = srv
		unwrapped++
	}

	if unwrapped == 0 {
		return 0, nil
	}
	root["mcpServers"] = servers
	out, err := json.MarshalIndent(root, "", "  ")
	if err != nil {
		return 0, err
	}
	return unwrapped, os.WriteFile(path, append(out, '\n'), 0o644)
}

// UnmergeClaudeSettings removes Wineguard hooks from .claude/settings.json while preserving other settings.
func UnmergeClaudeSettings(path string) error {
	raw, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	var root map[string]any
	if err := json.Unmarshal(raw, &root); err != nil {
		return err
	}
	hooksMap, ok := root["hooks"].(map[string]any)
	if !ok {
		return nil
	}
	for event, val := range hooksMap {
		list, ok := val.([]any)
		if !ok {
			continue
		}
		var kept []any
		for _, item := range list {
			b, _ := json.Marshal(item)
			if !strings.Contains(string(b), "wineguard hook claude") {
				kept = append(kept, item)
			}
		}
		if len(kept) == 0 {
			delete(hooksMap, event)
		} else {
			hooksMap[event] = kept
		}
	}
	if len(hooksMap) == 0 {
		delete(root, "hooks")
	} else {
		root["hooks"] = hooksMap
	}
	out, err := json.MarshalIndent(root, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, append(out, '\n'), 0o644)
}

// UnmergeCursorHooks removes Wineguard hooks from .cursor/hooks.json while preserving other hooks.
func UnmergeCursorHooks(path string) error {
	raw, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	var root map[string]any
	if err := json.Unmarshal(raw, &root); err != nil {
		return err
	}
	hooksMap, ok := root["hooks"].(map[string]any)
	if !ok {
		return nil
	}
	for event, val := range hooksMap {
		list, ok := val.([]any)
		if !ok {
			continue
		}
		var kept []any
		for _, item := range list {
			b, _ := json.Marshal(item)
			if !strings.Contains(string(b), "wineguard hook cursor") {
				kept = append(kept, item)
			}
		}
		if len(kept) == 0 {
			delete(hooksMap, event)
		} else {
			hooksMap[event] = kept
		}
	}
	root["hooks"] = hooksMap
	out, err := json.MarshalIndent(root, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, append(out, '\n'), 0o644)
}

// UnmergeGitHook removes a Wineguard command line from a Git hook script.
func UnmergeGitHook(path, cmdLine string) error {
	raw, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	var kept []string
	for _, line := range strings.Split(string(raw), "\n") {
		if strings.TrimSpace(line) == cmdLine {
			continue
		}
		kept = append(kept, line)
	}
	content := strings.Join(kept, "\n")
	if strings.TrimSpace(content) == "#!/bin/sh" || strings.TrimSpace(content) == "" {
		return os.Remove(path)
	}
	return os.WriteFile(path, []byte(content), 0o755)
}

// MergeWindsurfHooks idempotently merges Wineguard Cascade hooks into .windsurf/hooks.json.
func MergeWindsurfHooks(path string) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	root := make(map[string]any)
	if raw, err := os.ReadFile(path); err == nil && len(strings.TrimSpace(string(raw))) > 0 {
		_ = json.Unmarshal(raw, &root)
	}
	hooksMap, ok := root["hooks"].(map[string]any)
	if !ok || hooksMap == nil {
		hooksMap = make(map[string]any)
	}
	ensureWindsurf := func(event string, showOutput bool) {
		var list []any
		if existing, ok := hooksMap[event].([]any); ok {
			list = existing
		}
		for _, item := range list {
			b, _ := json.Marshal(item)
			if strings.Contains(string(b), "wineguard hook windsurf") {
				hooksMap[event] = list
				return
			}
		}
		list = append(list, map[string]any{
			"command":     "wineguard hook windsurf",
			"show_output": showOutput,
		})
		hooksMap[event] = list
	}
	for _, ev := range []string{"pre_read_code", "pre_write_code", "pre_run_command", "pre_mcp_tool_use"} {
		ensureWindsurf(ev, true)
	}
	for _, ev := range []string{"post_write_code", "post_run_command"} {
		ensureWindsurf(ev, false)
	}
	root["hooks"] = hooksMap
	out, err := json.MarshalIndent(root, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, append(out, '\n'), 0o644)
}

// UnmergeWindsurfHooks removes Wineguard hooks from .windsurf/hooks.json.
func UnmergeWindsurfHooks(path string) error {
	raw, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	var root map[string]any
	if err := json.Unmarshal(raw, &root); err != nil {
		return err
	}
	hooksMap, ok := root["hooks"].(map[string]any)
	if !ok {
		return nil
	}
	for event, val := range hooksMap {
		list, ok := val.([]any)
		if !ok {
			continue
		}
		var kept []any
		for _, item := range list {
			b, _ := json.Marshal(item)
			if !strings.Contains(string(b), "wineguard hook windsurf") {
				kept = append(kept, item)
			}
		}
		if len(kept) == 0 {
			delete(hooksMap, event)
		} else {
			hooksMap[event] = kept
		}
	}
	root["hooks"] = hooksMap
	out, err := json.MarshalIndent(root, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, append(out, '\n'), 0o644)
}

// MergeGeminiSettings idempotently merges Wineguard BeforeTool/AfterTool hooks into .gemini/settings.json.
func MergeGeminiSettings(path string) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	root := make(map[string]any)
	if raw, err := os.ReadFile(path); err == nil && len(strings.TrimSpace(string(raw))) > 0 {
		_ = json.Unmarshal(raw, &root)
	}
	hooksMap, ok := root["hooks"].(map[string]any)
	if !ok || hooksMap == nil {
		hooksMap = make(map[string]any)
	}
	ensureGemini := func(event, matcher string) {
		var list []any
		if existing, ok := hooksMap[event].([]any); ok {
			list = existing
		}
		for _, item := range list {
			b, _ := json.Marshal(item)
			if strings.Contains(string(b), "wineguard hook gemini") {
				hooksMap[event] = list
				return
			}
		}
		list = append(list, map[string]any{
			"matcher": matcher,
			"hooks": []any{
				map[string]any{
					"name":    "wineguard",
					"type":    "command",
					"command": "wineguard hook gemini",
				},
			},
		})
		hooksMap[event] = list
	}
	ensureGemini("BeforeTool", ".*")
	ensureGemini("AfterTool", "write_file|replace|run_shell_command")
	root["hooks"] = hooksMap
	out, err := json.MarshalIndent(root, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, append(out, '\n'), 0o644)
}

// UnmergeGeminiSettings removes Wineguard hooks from .gemini/settings.json.
func UnmergeGeminiSettings(path string) error {
	raw, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	var root map[string]any
	if err := json.Unmarshal(raw, &root); err != nil {
		return err
	}
	hooksMap, ok := root["hooks"].(map[string]any)
	if !ok {
		return nil
	}
	for event, val := range hooksMap {
		list, ok := val.([]any)
		if !ok {
			continue
		}
		var kept []any
		for _, item := range list {
			b, _ := json.Marshal(item)
			if !strings.Contains(string(b), "wineguard hook gemini") {
				kept = append(kept, item)
			}
		}
		if len(kept) == 0 {
			delete(hooksMap, event)
		} else {
			hooksMap[event] = kept
		}
	}
	if len(hooksMap) == 0 {
		delete(root, "hooks")
	} else {
		root["hooks"] = hooksMap
	}
	out, err := json.MarshalIndent(root, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, append(out, '\n'), 0o644)
}
