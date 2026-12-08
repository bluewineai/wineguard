package state

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"wineguard/cli/pkg/types"
)

type Engine struct {
	RepoRoot    string
	LockFile    string
	JournalFile string
}

func NewEngine(repoRoot string) *Engine {
	wgDir := filepath.Join(repoRoot, ".wineguard")
	return &Engine{
		RepoRoot:    repoRoot,
		LockFile:    filepath.Join(wgDir, "state.lock"),
		JournalFile: filepath.Join(wgDir, "journal.vault"),
	}
}

func (e *Engine) withLock(fn func() error) error {
	if err := os.MkdirAll(filepath.Dir(e.LockFile), 0o755); err != nil {
		return err
	}
	f, err := os.OpenFile(e.LockFile, os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		return err
	}
	defer f.Close()
	if err := lockFileExclusive(f); err != nil {
		return err
	}
	defer unlockFile(f)
	return fn()
}

func (e *Engine) ensureShadowInitUnlocked() error {
	if err := os.MkdirAll(e.objectsDir(), 0o755); err != nil {
		return err
	}
	if err := os.MkdirAll(e.refsHeadsDir(), 0o755); err != nil {
		return err
	}
	if err := os.MkdirAll(e.refsTagsDir(), 0o755); err != nil {
		return err
	}
	if _, err := os.Stat(e.headFile()); os.IsNotExist(err) {
		return e.writeHeadRefUnlocked("main")
	}
	return nil
}

func (e *Engine) currentBranchUnlocked() string {
	br, _ := e.readHeadRefUnlocked()
	if br == "" {
		return "main"
	}
	return br
}

func (e *Engine) snapshotUnlocked(message string) (types.SnapshotHash, error) {
	if err := e.ensureShadowInitUnlocked(); err != nil {
		return "", err
	}
	_, treeHash, err := e.captureWorkspaceTreeUnlocked()
	if err != nil {
		return "", err
	}
	branch, parentHash := e.readHeadRefUnlocked()
	var parents []string
	if parentHash != "" {
		parents = []string{parentHash}
	}
	commitBytes, _ := json.Marshal(CommitObject{
		TreeHash:  treeHash,
		Parents:   parents,
		Message:   message,
		Timestamp: time.Now().UTC().Format(time.RFC3339),
	})
	commitHash, err := e.writeObjectUnlocked("commit", commitBytes)
	if err != nil {
		return "", err
	}
	if branch != "HEAD" {
		if err := e.writeBranchRefUnlocked(branch, commitHash); err != nil {
			return "", err
		}
	}
	short := commitHash
	if len(short) > 12 {
		short = short[:12]
	}
	return types.SnapshotHash(short), nil
}

func (e *Engine) ShowFileAt(commitHash types.SnapshotHash, relPath string) (string, bool) {
	if commitHash == "" {
		return "", false
	}
	tree, err := e.ReadCommitTree(string(commitHash))
	if err != nil {
		return "", false
	}
	ent, ok := tree.Entries[filepath.ToSlash(relPath)]
	if !ok {
		return "", false
	}
	data, err := e.ReadBlob(ent.Blob)
	if err != nil {
		return "", false
	}
	return string(data), true
}

func (e *Engine) diffTrees(oldTree, newTree *TreeObject, pathspecs []string) string {
	seen := make(map[string]bool)
	var paths []string
	for p := range oldTree.Entries {
		seen[p] = true
		paths = append(paths, p)
	}
	for p := range newTree.Entries {
		if !seen[p] {
			paths = append(paths, p)
		}
	}
	sortStrings(paths)

	var out []string
	// Detect exact-blob renames between deleted and added paths
	renames := make(map[string]string) // oldPath -> newPath
	renamedNew := make(map[string]bool)
	for _, oldP := range paths {
		oe, hasOld := oldTree.Entries[oldP]
		if !hasOld {
			continue
		}
		if _, hasNew := newTree.Entries[oldP]; hasNew {
			continue
		}
		for _, newP := range paths {
			if renamedNew[newP] {
				continue
			}
			ne, hasNew := newTree.Entries[newP]
			if !hasNew {
				continue
			}
			if _, inOld := oldTree.Entries[newP]; inOld {
				continue
			}
			if oe.Blob == ne.Blob {
				renames[oldP] = newP
				renamedNew[newP] = true
				out = append(out, fmt.Sprintf("rename from %s\nrename to %s", oldP, newP))
				break
			}
		}
	}

	for _, p := range paths {
		if _, isRenamedOld := renames[p]; isRenamedOld || renamedNew[p] {
			continue
		}
		if !matchesPathspecs(p, pathspecs) {
			continue
		}
		oe, hasOld := oldTree.Entries[p]
		ne, hasNew := newTree.Entries[p]
		if hasOld && hasNew && oe.Blob == ne.Blob {
			continue
		}
		var oldBytes, newBytes []byte
		if hasOld {
			if b, err := e.ReadBlob(oe.Blob); err == nil {
				oldBytes = b
			}
		}
		if hasNew {
			if b, err := e.ReadBlob(ne.Blob); err == nil {
				newBytes = b
			}
		}
		if IsBinaryData(oldBytes) || IsBinaryData(newBytes) {
			out = append(out, fmt.Sprintf("Binary files a/%s and b/%s differ", p, p))
			continue
		}
		if ud := UnifiedDiff(p, string(oldBytes), string(newBytes)); ud != "" {
			out = append(out, ud)
		}
	}
	return strings.Join(out, "\n")
}

func sortStrings(s []string) {
	for i := 1; i < len(s); i++ {
		for j := i; j > 0 && s[j] < s[j-1]; j-- {
			s[j], s[j-1] = s[j-1], s[j]
		}
	}
}
