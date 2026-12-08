package daemon

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"os"
	"path/filepath"
	"sync"
	"time"

	"wineguard/cli/internal/config"
)

type RepoEntry struct {
	RepoHash      string `json:"repo_hash"`
	AbsPath       string `json:"abs_path"`
	RepoName      string `json:"repo_name"`
	WorkspaceID   string `json:"workspace_id,omitempty"`
	WorkspaceSlug string `json:"workspace_slug,omitempty"`
	LastActive    string `json:"last_active"`
}

type RepoRegistry struct {
	Repos map[string]RepoEntry `json:"repos"`
}

var registryMu sync.Mutex

func RegistryPath() string {
	home, err := os.UserHomeDir()
	if err != nil {
		return filepath.Join(os.TempDir(), ".wineguard", "repos.json")
	}
	return filepath.Join(home, ".wineguard", "repos.json")
}

func ComputeRepoHash(workspaceOrOrgID, repoRoot string) string {
	if workspaceOrOrgID == "" {
		workspaceOrOrgID = "local"
	}
	mac := hmac.New(sha256.New, []byte(workspaceOrOrgID))
	mac.Write([]byte(filepath.Clean(repoRoot)))
	return "repo_" + hex.EncodeToString(mac.Sum(nil)[:12])
}

func RegisterRepo(repoRoot, workspaceOrOrgID string) {
	RegisterRepoForWorkspace(repoRoot, workspaceOrOrgID, "")
}

func RegisterRepoForWorkspace(repoRoot, workspaceID, workspaceSlug string) {
	if repoRoot == "" {
		return
	}
	abs, err := filepath.Abs(repoRoot)
	if err != nil {
		abs = repoRoot
	}
	abs = filepath.Clean(abs)

	if workspaceID == "" || workspaceSlug == "" {
		if cfg, err := config.LoadPolicy(abs); err == nil && cfg != nil {
			if workspaceID == "" {
				workspaceID = cfg.WorkspaceID
			}
			if workspaceSlug == "" {
				workspaceSlug = cfg.WorkspaceSlug
			}
		}
	}

	registryMu.Lock()
	defer registryMu.Unlock()

	regPath := RegistryPath()
	_ = os.MkdirAll(filepath.Dir(regPath), 0o700)

	reg := RepoRegistry{Repos: make(map[string]RepoEntry)}
	if data, err := os.ReadFile(regPath); err == nil {
		_ = json.Unmarshal(data, &reg)
		if reg.Repos == nil {
			reg.Repos = make(map[string]RepoEntry)
		}
	}

	// Preserve existing workspace binding from repos.json if still unspecified
	if workspaceID == "" {
		for _, entry := range reg.Repos {
			if filepath.Clean(entry.AbsPath) == abs && entry.WorkspaceID != "" {
				workspaceID = entry.WorkspaceID
				if workspaceSlug == "" {
					workspaceSlug = entry.WorkspaceSlug
				}
				break
			}
		}
	}

	_ = workspaceID
	_ = workspaceSlug

	hash := ComputeRepoHash(workspaceID, abs)

	// Remove stale entries pointing to the same directory with a different workspace hash
	for k, entry := range reg.Repos {
		if k != hash && filepath.Clean(entry.AbsPath) == abs {
			delete(reg.Repos, k)
		}
	}

	reg.Repos[hash] = RepoEntry{
		RepoHash:      hash,
		AbsPath:       abs,
		RepoName:      filepath.Base(abs),
		WorkspaceID:   workspaceID,
		WorkspaceSlug: workspaceSlug,
		LastActive:    time.Now().UTC().Format(time.RFC3339),
	}

	if out, err := json.MarshalIndent(reg, "", "  "); err == nil {
		_ = os.WriteFile(regPath, out, 0o600)
	}
}

func LookupRepoPath(repoHash string) (string, bool) {
	if repoHash == "" {
		return "", false
	}
	registryMu.Lock()
	defer registryMu.Unlock()

	data, err := os.ReadFile(RegistryPath())
	if err != nil {
		return "", false
	}
	var reg RepoRegistry
	if json.Unmarshal(data, &reg) != nil || reg.Repos == nil {
		return "", false
	}
	entry, ok := reg.Repos[repoHash]
	if !ok || entry.AbsPath == "" {
		return "", false
	}
	return entry.AbsPath, true
}

func LookupRepoWorkspace(repoRoot string) (workspaceID, workspaceSlug string, ok bool) {
	if repoRoot == "" {
		return "", "", false
	}
	abs, err := filepath.Abs(repoRoot)
	if err != nil {
		abs = repoRoot
	}
	abs = filepath.Clean(abs)

	registryMu.Lock()
	defer registryMu.Unlock()

	data, err := os.ReadFile(RegistryPath())
	if err != nil {
		return "", "", false
	}
	var reg RepoRegistry
	if json.Unmarshal(data, &reg) != nil || reg.Repos == nil {
		return "", "", false
	}
	for _, entry := range reg.Repos {
		if filepath.Clean(entry.AbsPath) == abs && entry.WorkspaceID != "" {
			return entry.WorkspaceID, entry.WorkspaceSlug, true
		}
	}
	return "", "", false
}

// UnregisterRepo removes a repository from ~/.wineguard/repos.json.
func UnregisterRepo(repoRoot string) {
	if repoRoot == "" {
		return
	}
	abs, err := filepath.Abs(repoRoot)
	if err != nil {
		abs = repoRoot
	}
	abs = filepath.Clean(abs)

	registryMu.Lock()
	defer registryMu.Unlock()

	regPath := RegistryPath()
	data, err := os.ReadFile(regPath)
	if err != nil {
		return
	}
	var reg RepoRegistry
	if json.Unmarshal(data, &reg) != nil || reg.Repos == nil {
		return
	}
	changed := false
	for k, entry := range reg.Repos {
		if filepath.Clean(entry.AbsPath) == abs {
			delete(reg.Repos, k)
			changed = true
		}
	}
	if changed {
		if out, err := json.MarshalIndent(reg, "", "  "); err == nil {
			_ = os.WriteFile(regPath, out, 0o600)
		}
	}
}
