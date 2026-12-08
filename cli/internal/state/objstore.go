package state

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
	"sync"

	"github.com/klauspost/compress/zstd"

	"wineguard/cli/internal/config"
)

type TreeEntry struct {
	Path string `json:"path"`
	Mode uint32 `json:"mode"`
	Blob string `json:"blob"` // sha256 hex of blob
}

type TreeObject struct {
	Entries map[string]TreeEntry `json:"entries"` // relSlash -> TreeEntry
}

type CommitObject struct {
	TreeHash  string   `json:"tree"`
	Parents   []string `json:"parents,omitempty"`
	Message   string   `json:"message"`
	Timestamp string   `json:"timestamp"`
}

var (
	zstdEncOnce sync.Once
	zstdEnc     *zstd.Encoder
	zstdDecOnce sync.Once
	zstdDec     *zstd.Decoder
)

func getZstdEnc() *zstd.Encoder {
	zstdEncOnce.Do(func() {
		zstdEnc, _ = zstd.NewWriter(nil)
	})
	return zstdEnc
}

func getZstdDec() *zstd.Decoder {
	zstdDecOnce.Do(func() {
		zstdDec, _ = zstd.NewReader(nil)
	})
	return zstdDec
}

func (e *Engine) objectsDir() string {
	return filepath.Join(e.RepoRoot, ".wineguard", "objects")
}

func (e *Engine) refsHeadsDir() string {
	return filepath.Join(e.RepoRoot, ".wineguard", "refs", "heads")
}

func (e *Engine) refsTagsDir() string {
	return filepath.Join(e.RepoRoot, ".wineguard", "refs", "tags")
}

func (e *Engine) headFile() string {
	return filepath.Join(e.RepoRoot, ".wineguard", "HEAD")
}

func (e *Engine) objectPath(hash string) string {
	if len(hash) < 4 {
		return filepath.Join(e.objectsDir(), hash)
	}
	return filepath.Join(e.objectsDir(), hash[:2], hash[2:])
}

func (e *Engine) writeObjectUnlocked(kind string, raw []byte) (string, error) {
	header := fmt.Sprintf("%s %d\x00", kind, len(raw))
	full := append([]byte(header), raw...)
	sum := sha256.Sum256(full)
	hash := hex.EncodeToString(sum[:])

	objPath := e.objectPath(hash)
	if _, err := os.Stat(objPath); err == nil {
		return hash, nil
	}
	if err := os.MkdirAll(filepath.Dir(objPath), 0o755); err != nil {
		return "", err
	}
	compressed := getZstdEnc().EncodeAll(full, make([]byte, 0, len(full)))
	return hash, os.WriteFile(objPath, compressed, 0o444)
}

func (e *Engine) readObjectUnlocked(hash string) (string, []byte, error) {
	// Support short hash prefix lookup
	resolved := hash
	if len(hash) < 64 && len(hash) >= 4 {
		prefixDir := filepath.Join(e.objectsDir(), hash[:2])
		entries, err := os.ReadDir(prefixDir)
		if err == nil {
			rest := hash[2:]
			for _, ent := range entries {
				if strings.HasPrefix(ent.Name(), rest) {
					resolved = hash[:2] + ent.Name()
					break
				}
			}
		}
	}

	compressed, err := os.ReadFile(e.objectPath(resolved))
	if err != nil {
		if kind, data, ok, pErr := e.readFromPackUnlocked(hash); ok {
			return kind, data, pErr
		}
		return "", nil, err
	}
	full, err := getZstdDec().DecodeAll(compressed, nil)
	if err != nil {
		return "", nil, err
	}
	nul := -1
	for i, b := range full {
		if b == 0 {
			nul = i
			break
		}
	}
	if nul < 0 {
		return "", nil, fmt.Errorf("corrupt object %s", resolved)
	}
	parts := strings.SplitN(string(full[:nul]), " ", 2)
	return parts[0], full[nul+1:], nil
}

func (e *Engine) ReadBlob(blobHash string) ([]byte, error) {
	kind, data, err := e.readObjectUnlocked(blobHash)
	if err != nil {
		return nil, err
	}
	if kind != "blob" {
		return nil, fmt.Errorf("expected blob, got %s", kind)
	}
	return data, nil
}

func (e *Engine) ReadCommit(commitHash string) (*CommitObject, error) {
	kind, data, err := e.readObjectUnlocked(commitHash)
	if err != nil {
		return nil, err
	}
	if kind != "commit" {
		return nil, fmt.Errorf("expected commit, got %s", kind)
	}
	var c CommitObject
	if err := json.Unmarshal(data, &c); err != nil {
		return nil, err
	}
	return &c, nil
}

func (e *Engine) ReadTree(treeHash string) (*TreeObject, error) {
	if treeHash == "" {
		return &TreeObject{Entries: make(map[string]TreeEntry)}, nil
	}
	kind, data, err := e.readObjectUnlocked(treeHash)
	if err != nil {
		return nil, err
	}
	if kind != "tree" {
		return nil, fmt.Errorf("expected tree, got %s", kind)
	}
	var t TreeObject
	if err := json.Unmarshal(data, &t); err != nil {
		return nil, err
	}
	if t.Entries == nil {
		t.Entries = make(map[string]TreeEntry)
	}
	return &t, nil
}

func (e *Engine) ReadCommitTree(commitHash string) (*TreeObject, error) {
	if commitHash == "" {
		return &TreeObject{Entries: make(map[string]TreeEntry)}, nil
	}
	c, err := e.ReadCommit(commitHash)
	if err != nil {
		return nil, err
	}
	return e.ReadTree(c.TreeHash)
}

// CaptureWorkspaceTree walks RepoRoot in parallel, uses the stat-cached index
// (.wineguard/index.vault) to skip unchanged files, writes Zstd-compressed blobs
// for modified files, and returns the TreeObject + tree SHA-256.
func (e *Engine) captureWorkspaceTreeUnlocked() (*TreeObject, string, error) {
	ignorePatterns := config.LoadIgnorePatterns(e.RepoRoot)
	prevIdx := e.loadIndexUnlocked()
	newIdx := &WorkspaceIndex{Version: 1, Entries: make(map[string]IndexEntry)}

	type fileJob struct {
		rel     string
		abs     string
		mode    uint32
		size    int64
		mtimeNS int64
	}
	var jobs []fileJob
	entries := make(map[string]TreeEntry)

	err := filepath.WalkDir(e.RepoRoot, func(path string, d fs.DirEntry, wErr error) error {
		if wErr != nil {
			return nil
		}
		if path == e.RepoRoot {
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
		if d.Type()&os.ModeSymlink != 0 {
			return nil
		}
		info, iErr := d.Info()
		mode := uint32(0o644)
		var size, mtimeNS int64
		if iErr == nil {
			mode = normalizeFileMode(info.Mode().Perm())
			size = info.Size()
			mtimeNS = info.ModTime().UnixNano()
		}
		if cached, ok := prevIdx.Entries[relSlash]; ok && cached.MtimeNS == mtimeNS && cached.Size == size && cached.Mode == mode && cached.Blob != "" {
			if e.objectExistsUnlocked(cached.Blob) {
				entries[relSlash] = TreeEntry{Path: relSlash, Mode: mode, Blob: cached.Blob}
				newIdx.Entries[relSlash] = cached
				return nil
			}
		}
		jobs = append(jobs, fileJob{rel: relSlash, abs: path, mode: mode, size: size, mtimeNS: mtimeNS})
		return nil
	})
	if err != nil {
		return nil, "", err
	}

	if len(jobs) > 0 {
		workers := runtime.NumCPU()
		if workers > 8 {
			workers = 8
		}
		if workers < 2 {
			workers = 2
		}

		jobCh := make(chan fileJob, len(jobs))
		for _, j := range jobs {
			jobCh <- j
		}
		close(jobCh)

		var mu sync.Mutex
		var wg sync.WaitGroup
		var firstErr error

		for i := 0; i < workers; i++ {
			wg.Add(1)
			go func() {
				defer wg.Done()
				for j := range jobCh {
					data, rErr := os.ReadFile(j.abs)
					if rErr != nil {
						continue
					}
					blobHash, wErr := e.writeObjectUnlocked("blob", data)
					mu.Lock()
					if wErr != nil && firstErr == nil {
						firstErr = wErr
					} else if wErr == nil {
						entries[j.rel] = TreeEntry{Path: j.rel, Mode: j.mode, Blob: blobHash}
						newIdx.Entries[j.rel] = IndexEntry{
							MtimeNS: j.mtimeNS,
							Size:    j.size,
							Mode:    j.mode,
							Blob:    blobHash,
						}
					}
					mu.Unlock()
				}
			}()
		}
		wg.Wait()
		if firstErr != nil {
			return nil, "", firstErr
		}
	}

	_ = e.saveIndexUnlocked(newIdx)

	// Deterministic canonical JSON for tree hashing
	keys := make([]string, 0, len(entries))
	for k := range entries {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	ordered := make([]TreeEntry, 0, len(keys))
	for _, k := range keys {
		ordered = append(ordered, entries[k])
	}
	treeBytes, _ := json.Marshal(TreeObject{Entries: entries})
	_ = ordered
	treeHash, err := e.writeObjectUnlocked("tree", treeBytes)
	if err != nil {
		return nil, "", err
	}
	return &TreeObject{Entries: entries}, treeHash, nil
}

func (e *Engine) readHeadRefUnlocked() (branch string, commitHash string) {
	data, err := os.ReadFile(e.headFile())
	if err != nil {
		return "main", ""
	}
	s := strings.TrimSpace(string(data))
	if strings.HasPrefix(s, "ref: refs/heads/") {
		br := strings.TrimPrefix(s, "ref: refs/heads/")
		cData, _ := os.ReadFile(filepath.Join(e.refsHeadsDir(), br))
		return br, strings.TrimSpace(string(cData))
	}
	return "HEAD", s
}

func (e *Engine) writeBranchRefUnlocked(branch, commitHash string) error {
	if err := os.MkdirAll(e.refsHeadsDir(), 0o755); err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(e.refsHeadsDir(), branch), []byte(commitHash+"\n"), 0o644)
}

func (e *Engine) writeHeadRefUnlocked(branch string) error {
	if err := os.MkdirAll(filepath.Dir(e.headFile()), 0o755); err != nil {
		return err
	}
	return os.WriteFile(e.headFile(), []byte("ref: refs/heads/"+branch+"\n"), 0o644)
}

func (e *Engine) restoreTreeUnlocked(targetTree *TreeObject, skipFiles []string) error {
	ignorePatterns := config.LoadIgnorePatterns(e.RepoRoot)

	// 1. Delete tracked/unignored files not present in targetTree (unless in skipFiles)
	_ = filepath.WalkDir(e.RepoRoot, func(path string, d fs.DirEntry, wErr error) error {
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
		if matchesSkipFile(relSlash, skipFiles) {
			return nil
		}
		if _, exists := targetTree.Entries[relSlash]; !exists {
			_ = os.Remove(path)
		}
		return nil
	})

	// 2. Write all entries from targetTree (unless in skipFiles)
	for relSlash, ent := range targetTree.Entries {
		if matchesSkipFile(relSlash, skipFiles) {
			continue
		}
		data, err := e.ReadBlob(ent.Blob)
		if err != nil {
			return err
		}
		full := filepath.Join(e.RepoRoot, filepath.FromSlash(relSlash))
		if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
			return err
		}
		perm := os.FileMode(ent.Mode)
		if perm == 0 {
			perm = 0o644
		}
		if err := os.WriteFile(full, data, perm); err != nil {
			return err
		}
		_ = os.Chmod(full, perm)
	}
	return nil
}
