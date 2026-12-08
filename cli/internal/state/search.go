package state

import (
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"

	"wineguard/cli/internal/config"
	"wineguard/cli/pkg/types"
)

type SearchMatch struct {
	StepID  types.StepID `json:"step_id"`
	Tool    string       `json:"tool"`
	Target  string       `json:"target"`
	Excerpt string       `json:"excerpt"`
}

// SearchJournal searches step metadata, SQL compensations, and optionally step diffs (--diff).
func (e *Engine) SearchJournal(query string, diffMode bool, limit int) ([]SearchMatch, error) {
	if query == "" {
		return nil, fmt.Errorf("search query required")
	}
	records, err := e.ReadJournal()
	if err != nil {
		return nil, err
	}
	if limit <= 0 {
		limit = 50
	}

	var matches []SearchMatch
	qLower := strings.ToLower(query)

	var prevHash types.SnapshotHash
	for _, r := range records {
		matched := false
		excerpt := r.Target

		if strings.Contains(strings.ToLower(r.Target), qLower) ||
			strings.Contains(strings.ToLower(r.Tool), qLower) ||
			strings.Contains(strings.ToLower(r.Reason), qLower) {
			matched = true
		}

		if !matched && diffMode && r.SnapshotHash != "" && prevHash != "" && r.SnapshotHash != prevHash {
			tOld, err1 := e.ReadCommitTree(string(prevHash))
			tNew, err2 := e.ReadCommitTree(string(r.SnapshotHash))
			if err1 == nil && err2 == nil {
				diffText := e.diffTrees(tOld, tNew, nil)
				for _, line := range strings.Split(diffText, "\n") {
					if (strings.HasPrefix(line, "+") || strings.HasPrefix(line, "-")) &&
						!strings.HasPrefix(line, "+++") && !strings.HasPrefix(line, "---") &&
						strings.Contains(strings.ToLower(line), qLower) {
						matched = true
						excerpt = strings.TrimSpace(line)
						break
					}
				}
			}
		}

		if r.SnapshotHash != "" && (r.Decision == types.DecisionAllowed || r.Decision == types.DecisionWarned) {
			prevHash = r.SnapshotHash
		}

		if matched {
			matches = append(matches, SearchMatch{
				StepID:  r.StepID,
				Tool:    r.Tool,
				Target:  r.Target,
				Excerpt: excerpt,
			})
			if len(matches) >= limit {
				break
			}
		}
	}
	return matches, nil
}

// CleanUntracked lists or removes workspace files not present at sinceRev (default HEAD).
func (e *Engine) CleanUntracked(sinceRev string, force bool) ([]string, error) {
	if sinceRev == "" {
		sinceRev = "HEAD"
	}
	rec, err := e.ResolveRev(sinceRev)
	if err != nil {
		return nil, err
	}
	refTree, err := e.ReadCommitTree(string(rec.SnapshotHash))
	if err != nil {
		return nil, err
	}

	ignorePatterns := config.LoadIgnorePatterns(e.RepoRoot)
	var untracked []string

	err = filepath.WalkDir(e.RepoRoot, func(path string, d fs.DirEntry, wErr error) error {
		if wErr != nil || path == e.RepoRoot {
			return nil
		}
		rel, rErr := filepath.Rel(e.RepoRoot, path)
		if rErr != nil {
			return nil
		}
		relSlash := filepath.ToSlash(rel)
		if config.ShouldIgnore(ignorePatterns, relSlash) {
			if d.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		if d.IsDir() {
			return nil
		}
		if _, exists := refTree.Entries[relSlash]; !exists {
			untracked = append(untracked, relSlash)
			if force {
				_ = os.Remove(path)
			}
		}
		return nil
	})
	return untracked, err
}
