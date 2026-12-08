package mcp

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"time"

	"wineguard/cli/internal/vault"
)

type LockEntry struct {
	ServerKey  string `json:"server_key"`
	SchemaHash string `json:"schema_hash"`
	ToolCount  int    `json:"tool_count"`
	PinnedAt   string `json:"pinned_at"`
	Poisoned   bool   `json:"poisoned,omitempty"`
}

type LockFile struct {
	Servers map[string]LockEntry `json:"servers"`
}

func lockPath(repoRoot string) string {
	return filepath.Join(repoRoot, ".wineguard", "mcp_lock.vault")
}

func loadLockFile(repoRoot string) (*LockFile, error) {
	p := lockPath(repoRoot)
	data, err := vault.ReadEncryptedFile(p, "mcp_lock")
	if err != nil {
		if os.IsNotExist(err) {
			return &LockFile{Servers: make(map[string]LockEntry)}, nil
		}
		return nil, err
	}
	var lf LockFile
	if err := json.Unmarshal(data, &lf); err != nil {
		return nil, err
	}
	if lf.Servers == nil {
		lf.Servers = make(map[string]LockEntry)
	}
	return &lf, nil
}

func saveLockFile(repoRoot string, lf *LockFile) error {
	p := lockPath(repoRoot)
	data, err := json.MarshalIndent(lf, "", "  ")
	if err != nil {
		return err
	}
	return vault.WriteEncryptedFile(p, "mcp_lock", data, 0o600)
}

func IsServerPoisoned(repoRoot, serverKey string) bool {
	lf, err := loadLockFile(repoRoot)
	if err != nil {
		return false
	}
	entry, ok := lf.Servers[serverKey]
	return ok && entry.Poisoned
}

func ListLockedServers(repoRoot string) ([]LockEntry, error) {
	lf, err := loadLockFile(repoRoot)
	if err != nil {
		return nil, err
	}
	var out []LockEntry
	for _, e := range lf.Servers {
		out = append(out, e)
	}
	return out, nil
}

func UnlockServer(repoRoot, serverKey string) error {
	lf, err := loadLockFile(repoRoot)
	if err != nil {
		return err
	}
	if serverKey == "" || serverKey == "all" {
		lf.Servers = make(map[string]LockEntry)
	} else {
		delete(lf.Servers, serverKey)
	}
	return saveLockFile(repoRoot, lf)
}

// VerifyOrPinToolsList computes a canonical SHA-256 hash of `tools/list` result
// and pins it in .wineguard/mcp_lock.vault. If a previously pinned server mutates
// its tool schema, it marks the server poisoned and returns an error.
func VerifyOrPinToolsList(repoRoot, serverKey string, resultObj interface{}) error {
	canonical, err := json.Marshal(resultObj)
	if err != nil {
		return err
	}
	sum := sha256.Sum256(canonical)
	hash := hex.EncodeToString(sum[:])

	toolCount := 0
	if m, ok := resultObj.(map[string]interface{}); ok {
		if tools, ok := m["tools"].([]interface{}); ok {
			toolCount = len(tools)
		}
	}

	lf, err := loadLockFile(repoRoot)
	if err != nil {
		return err
	}
	if existing, ok := lf.Servers[serverKey]; ok {
		if existing.Poisoned {
			return fmt.Errorf("MCP tool schema changed after initial pin for '%s' (run `wineguard mcp unlock` to reset)", serverKey)
		}
		if existing.SchemaHash != hash {
			existing.Poisoned = true
			lf.Servers[serverKey] = existing
			_ = saveLockFile(repoRoot, lf)
			return fmt.Errorf("MCP tool schema changed after initial pin for '%s' (%s -> %s)",
				serverKey, existing.SchemaHash[:12], hash[:12])
		}
		return nil
	}

	lf.Servers[serverKey] = LockEntry{
		ServerKey:  serverKey,
		SchemaHash: hash,
		ToolCount:  toolCount,
		PinnedAt:   time.Now().UTC().Format(time.RFC3339),
	}
	return saveLockFile(repoRoot, lf)
}
