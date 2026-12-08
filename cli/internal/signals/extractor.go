package signals

import (
	"os"
	"path/filepath"
	"strings"

	"wineguard/cli/pkg/types"
)

func resolveWithAncestors(p string) string {
	p = filepath.Clean(p)
	if resolved, err := filepath.EvalSymlinks(p); err == nil {
		return resolved
	}
	var tail []string
	cur := p
	for {
		parent := filepath.Dir(cur)
		if parent == cur {
			break
		}
		tail = append([]string{filepath.Base(cur)}, tail...)
		cur = parent
		if resolved, err := filepath.EvalSymlinks(cur); err == nil {
			parts := append([]string{resolved}, tail...)
			return filepath.Join(parts...)
		}
	}
	return p
}

func expandHome(p string) string {
	if p == "~" || strings.HasPrefix(p, "~/") {
		if home, err := os.UserHomeDir(); err == nil {
			if p == "~" {
				return home
			}
			return filepath.Join(home, p[2:])
		}
	}
	return p
}

func ExtractFileSignals(repoRoot, toolName string, cat types.ToolCategory, targetPath string, sessionSteps int64, tainted bool) types.SignalContext {
	ctx := types.SignalContext{
		ToolName:         toolName,
		ToolCategory:     cat,
		SessionStepCount: sessionSteps,
		SessionTainted:   tainted,
	}
	if targetPath == "" {
		return ctx
	}

	expanded := expandHome(targetPath)
	resolvedRoot := resolveWithAncestors(repoRoot)

	absRaw := expanded
	if !filepath.IsAbs(expanded) {
		absRaw = filepath.Join(resolvedRoot, expanded)
	}
	if info, err := os.Lstat(absRaw); err == nil && info.Mode()&os.ModeSymlink != 0 {
		ctx.FileIsSymlink = true
	}

	absResolved := resolveWithAncestors(absRaw)
	rel, err := filepath.Rel(resolvedRoot, absResolved)
	if err != nil {
		ctx.FileRelPath = filepath.ToSlash(absResolved)
		ctx.FileAbsPath = filepath.ToSlash(absResolved)
		ctx.FileOutsideWorkspace = true
		return ctx
	}

	relSlash := filepath.ToSlash(rel)
	ctx.FileRelPath = relSlash
	ctx.FileAbsPath = filepath.ToSlash(absResolved)
	ctx.FileOutsideWorkspace = relSlash == ".." || strings.HasPrefix(relSlash, "../") || filepath.IsAbs(relSlash)
	return ctx
}

func ExtractCommandSignals(toolName, rawCmd string, sessionSteps int64, tainted bool) types.SignalContext {
	norm := strings.Join(strings.Fields(rawCmd), " ")
	tokens := strings.Fields(norm)
	return types.SignalContext{
		ToolName:         toolName,
		ToolCategory:     types.CategoryShell,
		CmdRaw:           norm,
		CmdTokens:        tokens,
		SessionStepCount: sessionSteps,
		SessionTainted:   tainted,
	}
}
