package policy

import (
	"testing"

	"wineguard/cli/internal/config"
	"wineguard/cli/internal/signals"
	"wineguard/cli/pkg/types"
)

func TestCELEngineFirstMatchWinsAndActions(t *testing.T) {
	cfg := config.DefaultPolicyConfig()
	// Prepend an explicit confirm rule before block rules
	cfg.Rules = append([]types.CELRule{
		{
			Match:  `tool.category == "write" && file.path.startsWith("infra/")`,
			Action: "confirm",
			Reason: "Infra change requires confirmation",
		},
	}, cfg.Rules...)

	eng, err := NewCELEngine(cfg)
	if err != nil {
		t.Fatalf("NewCELEngine failed: %v", err)
	}

	// Explicit allow on .env.example wins over .env* block
	sigExample := signals.ExtractFileSignals("/tmp/repo", "Read", types.CategoryRead, ".env.example", 1, false)
	if res := eng.Evaluate(sigExample); res.Verdict != types.VerdictAllow {
		t.Fatalf("expected ALLOW for .env.example, got %s", res.Verdict)
	}

	// Block .env read
	sigEnv := signals.ExtractFileSignals("/tmp/repo", "Read", types.CategoryRead, ".env", 2, false)
	if res := eng.Evaluate(sigEnv); res.Verdict != types.VerdictBlock {
		t.Fatalf("expected BLOCK for .env, got %s", res.Verdict)
	}

	// Confirm infra/main.tf write
	sigEsc := signals.ExtractFileSignals("/tmp/repo", "Write", types.CategoryWrite, "infra/main.tf", 3, false)
	if res := eng.Evaluate(sigEsc); res.Verdict != types.VerdictEscalate {
		t.Fatalf("expected ESCALATE for infra/main.tf, got %s", res.Verdict)
	}
}
