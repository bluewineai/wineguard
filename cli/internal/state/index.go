package state

import (
	"bytes"
	"encoding/json"
	"io/fs"
	"path/filepath"

	"wineguard/cli/internal/vault"
)

const indexVaultPurpose = "wineguard-index-v1"

// IndexEntry caches file stat metadata so unchanged files skip SHA-256 hashing.
type IndexEntry struct {
	MtimeNS int64  `json:"mtime_ns"`
	Size    int64  `json:"size"`
	Mode    uint32 `json:"mode"`
	Blob    string `json:"blob"`
}

// WorkspaceIndex is the stat-cached index persisted in .wineguard/index.vault.
type WorkspaceIndex struct {
	Version int                   `json:"version"`
	Entries map[string]IndexEntry `json:"entries"`
}

func (e *Engine) indexPath() string {
	return filepath.Join(e.RepoRoot, ".wineguard", "index.vault")
}

func (e *Engine) loadIndexUnlocked() *WorkspaceIndex {
	data, err := vault.ReadEncryptedFile(e.indexPath(), indexVaultPurpose)
	if err != nil {
		return &WorkspaceIndex{Version: 1, Entries: make(map[string]IndexEntry)}
	}
	var idx WorkspaceIndex
	if err := json.Unmarshal(data, &idx); err != nil || idx.Entries == nil {
		return &WorkspaceIndex{Version: 1, Entries: make(map[string]IndexEntry)}
	}
	return &idx
}

func (e *Engine) saveIndexUnlocked(idx *WorkspaceIndex) error {
	if idx == nil {
		return nil
	}
	if idx.Version == 0 {
		idx.Version = 1
	}
	raw, err := json.Marshal(idx)
	if err != nil {
		return err
	}
	return vault.WriteEncryptedFile(e.indexPath(), indexVaultPurpose, raw, 0o600)
}

// normalizeFileMode preserves POSIX executable bit (0755) vs regular file (0644).
func normalizeFileMode(perm fs.FileMode) uint32 {
	if perm&0o111 != 0 {
		return 0o755
	}
	return 0o644
}

// IsBinaryData detects binary content using Git's null-byte heuristic in the first 8 KB.
func IsBinaryData(data []byte) bool {
	if len(data) == 0 {
		return false
	}
	limit := len(data)
	if limit > 8192 {
		limit = 8192
	}
	return bytes.IndexByte(data[:limit], 0) >= 0
}

// RefreshIndex updates .wineguard/index.vault from the current workspace using the stat-cache fast path.
func (e *Engine) RefreshIndex() error {
	return e.withLock(func() error {
		_, _, err := e.captureWorkspaceTreeUnlocked()
		return err
	})
}
