package config

import (
	"bufio"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"time"

	"gopkg.in/yaml.v3"

	"wineguard/cli/pkg/types"
)

const ConfigFileName = "wineguard.yaml"

func DefaultPolicyConfig() *types.PolicyConfig {
	return &types.PolicyConfig{
		Version:              2,
		Mode:                 types.ModeEnforce,
		AutoCheckpoint:       true,
		ConfirmTimeout:       "45s",
		EscalationTimeoutSec: 45,
		OnTimeout:            "deny",
		Ignore:               DefaultIgnorePatterns(),
		Rules: []types.CELRule{
			{
				Match:  `tool.category in ["read", "write"] && file.path == ".env.example"`,
				Action: "allow",
			},
			{
				Match:  `tool.category in ["read", "write"] && (file.path.startsWith(".env") || file.path.endsWith(".pem") || file.path.endsWith(".key") || file.outside_workspace)`,
				Action: "block",
				Reason: "Credential files and paths outside workspace cannot be accessed by agents.",
			},
			{
				Match:  `tool.category == "write" && file.path.startsWith(".wineguard/")`,
				Action: "block",
				Reason: "Internal state directory cannot be modified directly.",
			},
			{
				Match:  `tool.category == "shell" && (cmd.raw.lowerAscii().contains("rm -rf") || cmd.raw.lowerAscii().contains("rm -r -f") || cmd.raw.lowerAscii().contains("git push --force") || cmd.raw.lowerAscii().contains("git push -f") || cmd.raw.lowerAscii().contains("curl | bash") || cmd.raw.lowerAscii().contains("wget | sh") || cmd.raw.lowerAscii().contains(".env") || cmd.raw.lowerAscii().contains(".pem") || cmd.raw.lowerAscii().contains(".key") || cmd.raw.lowerAscii().contains(".ssh") || cmd.raw.lowerAscii().contains(".aws"))`,
				Action: "block",
				Reason: "Destructive or credential-referencing shell command blocked.",
			},
		},
	}
}

func LoadPolicy(repoRoot string) (*types.PolicyConfig, error) {
	path := filepath.Join(repoRoot, ConfigFileName)
	data, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return DefaultPolicyConfig(), nil
		}
		return nil, err
	}
	var cfg types.PolicyConfig
	if err := yaml.Unmarshal(data, &cfg); err != nil {
		return nil, err
	}
	if len(cfg.Rules) == 0 && len(cfg.LegacyPolicies) > 0 {
		cfg.Rules = cfg.LegacyPolicies
		cfg.LegacyPolicies = nil
	}
	if cfg.Version == 0 {
		cfg.Version = 2
	}
	if cfg.Mode == "" {
		cfg.Mode = types.ModeEnforce
	}
	cfg.AutoCheckpoint = true
	if cfg.ConfirmTimeout != "" {
		if d, dErr := time.ParseDuration(cfg.ConfirmTimeout); dErr == nil && d > 0 {
			cfg.EscalationTimeoutSec = int(d.Seconds())
		}
	}
	if cfg.EscalationTimeoutSec <= 0 {
		cfg.EscalationTimeoutSec = 45
	}
	if cfg.OnTimeout == "" {
		cfg.OnTimeout = "deny"
	}
	return &cfg, nil
}

func SavePolicy(repoRoot string, cfg *types.PolicyConfig) error {
	data, err := yaml.Marshal(cfg)
	if err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(repoRoot, ConfigFileName), data, 0o644)
}

func DefaultIgnorePatterns() []string {
	return []string{
		".git/**",
		".wineguard/**",
		"node_modules/**",
		"dist/**",
		"*.log",
		"._*",
	}
}

func LoadIgnorePatterns(repoRoot string) []string {
	cfg, err := LoadPolicy(repoRoot)
	if err == nil && len(cfg.Ignore) > 0 {
		patterns := append([]string{}, cfg.Ignore...)
		// Always ensure .git, .wineguard, ._* are excluded
		must := []string{".git/", ".wineguard/", "._*"}
		seen := make(map[string]bool)
		for _, p := range patterns {
			seen[p] = true
		}
		for _, m := range must {
			if !seen[m] {
				patterns = append(patterns, m)
			}
		}
		return patterns
	}
	return DefaultIgnorePatterns()
}

// ShouldIgnore reports whether a slash-separated relative path matches any ignore pattern.
func ShouldIgnore(patterns []string, relPath string) bool {
	rel := strings.TrimPrefix(filepath.ToSlash(relPath), "./")
	rel = strings.TrimPrefix(rel, "/")
	if rel == "" || rel == "." {
		return false
	}
	base := filepath.Base(rel)
	for _, raw := range patterns {
		p := strings.TrimSpace(filepath.ToSlash(raw))
		if p == "" {
			continue
		}
		p = strings.TrimPrefix(p, "./")
		if strings.HasSuffix(p, "/") {
			dir := strings.TrimSuffix(p, "/")
			if rel == dir || strings.HasPrefix(rel, dir+"/") {
				return true
			}
			continue
		}
		if strings.HasSuffix(p, "/**") {
			dir := strings.TrimSuffix(p, "/**")
			if rel == dir || strings.HasPrefix(rel, dir+"/") {
				return true
			}
			continue
		}
		if ok, _ := filepath.Match(p, rel); ok {
			return true
		}
		if !strings.Contains(p, "/") {
			if ok, _ := filepath.Match(p, base); ok {
				return true
			}
		}
	}
	return false
}

// ToGitExcludePatterns converts glob patterns like `node_modules/**` into git info/exclude syntax.
func ToGitExcludePatterns(patterns []string) []string {
	var out []string
	for _, p := range patterns {
		p = strings.TrimSpace(p)
		if p == "" {
			continue
		}
		if strings.HasSuffix(p, "/**") {
			p = strings.TrimSuffix(p, "/**") + "/"
		}
		out = append(out, p)
	}
	return out
}

// LoadDotEnv loads .env.local then .env (without overwriting existing env vars).
func LoadDotEnv(dirs ...string) {
	for _, dir := range dirs {
		if dir == "" {
			continue
		}
		for _, name := range []string{".env.local", ".env"} {
			f, err := os.Open(filepath.Join(dir, name))
			if err != nil {
				continue
			}
			sc := bufio.NewScanner(f)
			for sc.Scan() {
				line := strings.TrimSpace(sc.Text())
				if line == "" || strings.HasPrefix(line, "#") {
					continue
				}
				line = strings.TrimPrefix(line, "export ")
				k, v, ok := strings.Cut(line, "=")
				if !ok {
					continue
				}
				k = strings.TrimSpace(k)
				v = strings.Trim(strings.TrimSpace(v), `"'`)
				if k != "" && os.Getenv(k) == "" {
					_ = os.Setenv(k, v)
				}
			}
			_ = f.Close()
		}
	}
}

type PauseState struct {
	Until string `json:"until"`
}

func pausePath(repoRoot string) string {
	return filepath.Join(repoRoot, ".wineguard", "pause.json")
}

func SetPause(repoRoot string, dur time.Duration) (time.Time, error) {
	until := time.Now().UTC().Add(dur)
	p := pausePath(repoRoot)
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		return until, err
	}
	b, _ := json.Marshal(PauseState{Until: until.Format(time.RFC3339)})
	return until, os.WriteFile(p, b, 0o644)
}

func ClearPause(repoRoot string) error {
	err := os.Remove(pausePath(repoRoot))
	if os.IsNotExist(err) {
		return nil
	}
	return err
}

func IsPaused(repoRoot string) bool {
	data, err := os.ReadFile(pausePath(repoRoot))
	if err != nil {
		return false
	}
	var ps PauseState
	if json.Unmarshal(data, &ps) != nil {
		return false
	}
	until, err := time.Parse(time.RFC3339, ps.Until)
	if err != nil {
		return false
	}
	if time.Now().UTC().Before(until) {
		return true
	}
	_ = os.Remove(pausePath(repoRoot))
	return false
}
