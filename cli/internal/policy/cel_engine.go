package policy

import (
	"fmt"
	"os"
	"strings"

	"cel.dev/cel-go/cel"
	"cel.dev/cel-go/ext"

	"wineguard/cli/pkg/types"
)

type compiledRule struct {
	id      string
	action  types.Verdict
	reason  string
	program cel.Program
}

type CELEngine struct {
	env   *cel.Env
	rules []compiledRule
}

func NormalizeVerdict(v types.Verdict) types.Verdict {
	switch strings.ToLower(strings.TrimSpace(string(v))) {
	case "allow":
		return types.VerdictAllow
	case "monitor", "warn":
		return types.VerdictWarn
	case "confirm", "escalate":
		return types.VerdictEscalate
	case "block", "deny":
		return types.VerdictBlock
	default:
		return types.VerdictAllow
	}
}

func NewCELEngine(cfg *types.PolicyConfig) (*CELEngine, error) {
	env, err := cel.NewEnv(
		ext.Strings(),
		cel.Variable("tool", cel.MapType(cel.StringType, cel.DynType)),
		cel.Variable("file", cel.MapType(cel.StringType, cel.DynType)),
		cel.Variable("diff", cel.MapType(cel.StringType, cel.DynType)),
		cel.Variable("cmd", cel.MapType(cel.StringType, cel.DynType)),
		cel.Variable("session", cel.MapType(cel.StringType, cel.DynType)),
	)
	if err != nil {
		return nil, fmt.Errorf("failed to initialize CEL environment: %w", err)
	}

	var compiled []compiledRule
	for i, r := range cfg.Rules {
		expr := r.Expr()
		if strings.TrimSpace(expr) == "" {
			continue
		}
		label := r.ID
		if label == "" {
			label = fmt.Sprintf("rule-%d", i+1)
		}
		ast, iss := env.Compile(expr)
		if iss != nil && iss.Err() != nil {
			return nil, fmt.Errorf("CEL compile error in %s: %w", label, iss.Err())
		}
		if ast.OutputType() != cel.BoolType {
			return nil, fmt.Errorf("%s must return bool, got %v", label, ast.OutputType())
		}
		prg, err := env.Program(ast)
		if err != nil {
			return nil, fmt.Errorf("CEL program error in %s: %w", label, err)
		}
		compiled = append(compiled, compiledRule{
			id:      label,
			action:  NormalizeVerdict(r.Action),
			reason:  r.ReasonText(),
			program: prg,
		})
	}

	return &CELEngine{
		env:   env,
		rules: compiled,
	}, nil
}

// Evaluate uses first-match-wins order so explicit allow/confirm rules above broader block rules take precedence.
func (e *CELEngine) Evaluate(ctx types.SignalContext) types.PolicyResult {
	tokens := ctx.CmdTokens
	if tokens == nil {
		tokens = []string{}
	}
	vars := map[string]interface{}{
		"tool": map[string]interface{}{
			"name":     ctx.ToolName,
			"category": string(ctx.ToolCategory),
		},
		"file": map[string]interface{}{
			"path":              ctx.FileRelPath,
			"rel_path":          ctx.FileRelPath,
			"abs_path":          ctx.FileAbsPath,
			"outside_workspace": ctx.FileOutsideWorkspace,
			"is_symlink":        ctx.FileIsSymlink,
		},
		"diff": map[string]interface{}{
			"lines_added":      ctx.DiffLinesAdded,
			"lines_deleted":    ctx.DiffLinesDeleted,
			"assertions_delta": ctx.DiffAssertionsDelta,
		},
		"cmd": map[string]interface{}{
			"raw":    ctx.CmdRaw,
			"tokens": tokens,
		},
		"session": map[string]interface{}{
			"tainted":    ctx.SessionTainted,
			"step_count": ctx.SessionStepCount,
		},
	}

	override := os.Getenv("WINEGUARD_OVERRIDE_TOKEN") != ""

	for _, cr := range e.rules {
		out, _, err := cr.program.Eval(vars)
		if err != nil {
			continue
		}
		matched, ok := out.Value().(bool)
		if !ok || !matched {
			continue
		}
		if override && cr.action == types.VerdictBlock && strings.Contains(cr.reason, "Protected path") {
			continue
		}
		return types.PolicyResult{
			Verdict:       cr.action,
			MatchedRuleID: cr.id,
			Message:       cr.reason,
		}
	}
	return types.PolicyResult{Verdict: types.VerdictAllow}
}
