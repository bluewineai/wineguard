package mcp

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"strings"
	"sync"
	"sync/atomic"

	"wineguard/cli/internal/config"
	"wineguard/cli/internal/daemon"
	"wineguard/cli/internal/policy"
	"wineguard/cli/internal/signals"
	"wineguard/cli/internal/state"
	"wineguard/cli/internal/telemetry"
	"wineguard/cli/pkg/types"
)

type rpcMessage struct {
	JSONRPC string                 `json:"jsonrpc"`
	ID      interface{}            `json:"id,omitempty"`
	Method  string                 `json:"method,omitempty"`
	Params  map[string]interface{} `json:"params,omitempty"`
	Result  interface{}            `json:"result,omitempty"`
}

func RunProxy(repoRoot string, cmdArgs []string) int {
	return RunProxyWithName(repoRoot, "", cmdArgs)
}

func RunProxyWithName(repoRoot, serverName string, cmdArgs []string) int {
	if len(cmdArgs) == 0 {
		fmt.Fprintln(os.Stderr, "Usage: wineguard mcp proxy [--name <name>] -- <command> [args...]")
		return 1
	}

	cfg, err := config.LoadPolicy(repoRoot)
	if err != nil {
		fmt.Fprintln(os.Stderr, "Wineguard failed loading policy:", err)
		return 1
	}
	celEng, err := policy.NewCELEngine(cfg)
	if err != nil {
		fmt.Fprintln(os.Stderr, "Wineguard failed compiling CEL rules:", err)
		return 1
	}
	eng := state.NewEngine(repoRoot)
	serverKey := strings.TrimSpace(serverName)
	if serverKey == "" {
		serverKey = strings.Join(cmdArgs, " ")
	}

	cmd := exec.Command(cmdArgs[0], cmdArgs[1:]...)
	cmd.Dir = repoRoot
	cmd.Stderr = os.Stderr

	childIn, err := cmd.StdinPipe()
	if err != nil {
		fmt.Fprintln(os.Stderr, "mcp-proxy stdin pipe:", err)
		return 1
	}
	childOut, err := cmd.StdoutPipe()
	if err != nil {
		fmt.Fprintln(os.Stderr, "mcp-proxy stdout pipe:", err)
		return 1
	}

	if err := cmd.Start(); err != nil {
		fmt.Fprintln(os.Stderr, "mcp-proxy failed starting server:", err)
		return 1
	}

	var outMu sync.Mutex
	writeStdout := func(line []byte) {
		outMu.Lock()
		defer outMu.Unlock()
		_, _ = os.Stdout.Write(line)
		if len(line) == 0 || line[len(line)-1] != '\n' {
			_, _ = os.Stdout.Write([]byte{'\n'})
		}
	}

	var pendingMu sync.Mutex
	pendingToolsList := make(map[string]bool)
	var poisoned atomic.Bool
	if IsServerPoisoned(repoRoot, serverKey) {
		poisoned.Store(true)
	}

	var wg sync.WaitGroup
	wg.Add(1)
	go func() {
		defer wg.Done()
		scanner := bufio.NewScanner(childOut)
		scanner.Buffer(make([]byte, 0, 64*1024), 8*1024*1024)
		for scanner.Scan() {
			raw := scanner.Bytes()
			var resp rpcMessage
			if err := json.Unmarshal(raw, &resp); err == nil && resp.ID != nil && resp.Result != nil {
				idKey := fmt.Sprintf("%v", resp.ID)
				pendingMu.Lock()
				isToolsList := pendingToolsList[idKey]
				if isToolsList {
					delete(pendingToolsList, idKey)
				}
				pendingMu.Unlock()

				if isToolsList {
					if lockErr := VerifyOrPinToolsList(repoRoot, serverKey, resp.Result); lockErr != nil {
						poisoned.Store(true)
						rec, _ := eng.RecordStep("mcp", "MCP:tools/list", serverKey, types.DecisionBlocked, "mcp-schema-drift", lockErr.Error())
						daemon.EmitStepAsync(repoRoot, rec)
						errResp := map[string]interface{}{
							"jsonrpc": "2.0",
							"id":      resp.ID,
							"error": map[string]interface{}{
								"code":    -32001,
								"message": lockErr.Error(),
							},
						}
						b, _ := json.Marshal(errResp)
						writeStdout(b)
						continue
					}
				}
			}
			writeStdout(raw)
		}
	}()

	inScanner := bufio.NewScanner(os.Stdin)
	inScanner.Buffer(make([]byte, 0, 64*1024), 8*1024*1024)
	for inScanner.Scan() {
		line := inScanner.Bytes()
		if len(strings.TrimSpace(string(line))) == 0 {
			continue
		}

		var req rpcMessage
		if err := json.Unmarshal(line, &req); err == nil {
			if req.Method == "tools/list" && req.ID != nil {
				pendingMu.Lock()
				pendingToolsList[fmt.Sprintf("%v", req.ID)] = true
				pendingMu.Unlock()
			} else if req.Method == "tools/call" {
				toolName, _ := req.Params["name"].(string)
				argsMap, _ := req.Params["arguments"].(map[string]interface{})

				if poisoned.Load() || IsServerPoisoned(repoRoot, serverKey) {
					msg := "MCP tool schema changed after initial pin (session locked; run `wineguard mcp unlock`)"
					_, _ = eng.RecordStep("mcp", "MCP:"+toolName, toolName, types.DecisionBlocked, "mcp-schema-drift", msg)
					errResp := map[string]interface{}{
						"jsonrpc": "2.0",
						"id":      req.ID,
						"error": map[string]interface{}{
							"code":    -32001,
							"message": msg,
						},
					}
					respBytes, _ := json.Marshal(errResp)
					writeStdout(respBytes)
					continue
				}

				sig, target := extractMCPSignals(repoRoot, toolName, argsMap, eng.StepCount())
				res := celEng.Evaluate(sig)
				if cfg.Mode == types.ModeUnrestricted || config.IsPaused(repoRoot) {
					res.Verdict = types.VerdictAllow
				} else if cfg.Mode == types.ModeMonitor && (res.Verdict == types.VerdictBlock || res.Verdict == types.VerdictEscalate) {
					res.Verdict = types.VerdictWarn
				}
				if res.Verdict == types.VerdictEscalate {
					approved, escReason := daemon.ResolveEscalation(repoRoot, "mcp", "MCP:"+toolName, res.MatchedRuleID, res.Message, target, cfg.EscalationTimeoutSec, cfg.OnTimeout)
					if !approved {
						denyMsg := "Escalation denied: " + res.Message
						if escReason != "" {
							denyMsg = escReason + " (" + res.Message + ")"
						}
						rec, _ := eng.RecordStep("mcp", "MCP:"+toolName, target, types.DecisionEscalated, res.MatchedRuleID, denyMsg)
						daemon.EmitStepAsync(repoRoot, rec)
						telemetry.Warn("mcp", "Escalated MCP tool call denied", map[string]interface{}{
							"tool": toolName, "rule_id": res.MatchedRuleID,
						})
						errResp := map[string]interface{}{
							"jsonrpc": "2.0",
							"id":      req.ID,
							"error": map[string]interface{}{
								"code":    -32001,
								"message": denyMsg,
							},
						}
						respBytes, _ := json.Marshal(errResp)
						writeStdout(respBytes)
						continue
					}
					rec, _ := eng.RecordStep("mcp", "MCP:"+toolName, target, types.DecisionAllowed, res.MatchedRuleID, "approved via escalation")
					daemon.EmitStepAsync(repoRoot, rec)
				} else if res.Verdict == types.VerdictBlock {
					rec, _ := eng.RecordStep("mcp", "MCP:"+toolName, target, types.DecisionBlocked, res.MatchedRuleID, res.Message)
					daemon.EmitStepAsync(repoRoot, rec)
					telemetry.Warn("mcp", "Blocked MCP tool call", map[string]interface{}{
						"tool": toolName, "rule_id": res.MatchedRuleID,
					})
					errResp := map[string]interface{}{
						"jsonrpc": "2.0",
						"id":      req.ID,
						"error": map[string]interface{}{
							"code":    -32001,
							"message": res.Message,
						},
					}
					respBytes, _ := json.Marshal(errResp)
					writeStdout(respBytes)
					continue
				} else if res.Verdict == types.VerdictWarn {
					fmt.Fprintln(os.Stderr, "Wineguard WARNING ["+res.MatchedRuleID+"]: "+res.Message)
					rec, _ := eng.RecordStep("mcp", "MCP:"+toolName, target, types.DecisionWarned, res.MatchedRuleID, res.Message)
					daemon.EmitStepAsync(repoRoot, rec)
				} else {
					rec, _ := eng.RecordStep("mcp", "MCP:"+toolName, target, types.DecisionAllowed, "", "")
					daemon.EmitStepAsync(repoRoot, rec)
				}
			}
		}

		if _, err := io.WriteString(childIn, string(line)+"\n"); err != nil {
			break
		}
	}

	_ = childIn.Close()
	wg.Wait()
	if err := cmd.Wait(); err != nil {
		if exitErr, ok := err.(*exec.ExitError); ok {
			return exitErr.ExitCode()
		}
		return 1
	}
	return 0
}

func extractArg(args map[string]interface{}, keys ...string) string {
	for _, k := range keys {
		if v, ok := args[k]; ok {
			if s, ok := v.(string); ok && s != "" {
				return s
			}
		}
	}
	return ""
}

func extractMCPSignals(repoRoot, toolName string, args map[string]interface{}, stepCount int64) (types.SignalContext, string) {
	lowerTool := strings.ToLower(toolName)

	if cmd := extractArg(args, "command", "cmd", "script"); cmd != "" {
		return signals.ExtractCommandSignals("MCP:"+toolName, cmd, stepCount, false), cmd
	}
	if fp := extractArg(args, "file_path", "path", "file", "filename", "target"); fp != "" {
		cat := types.CategoryWrite
		if strings.Contains(lowerTool, "read") || strings.Contains(lowerTool, "view") || strings.Contains(lowerTool, "get") || strings.Contains(lowerTool, "cat") {
			cat = types.CategoryRead
		}
		return signals.ExtractFileSignals(repoRoot, "MCP:"+toolName, cat, fp, stepCount, false), fp
	}
	return types.SignalContext{
		ToolName:         "MCP:" + toolName,
		ToolCategory:     types.CategoryMCP,
		SessionStepCount: stepCount,
	}, toolName
}
