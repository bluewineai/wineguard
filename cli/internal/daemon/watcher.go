package daemon

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/fsnotify/fsnotify"

	"wineguard/cli/internal/config"
	"wineguard/cli/internal/state"
)

// StartRepoWatcher watches all registered projects in ~/.wineguard/repos.json
// using fsnotify (kqueue/inotify/ReadDirectoryChangesW), debounced at 250ms,
// refreshing .wineguard/index.vault.
func StartRepoWatcher(stopCh <-chan struct{}) {
	watcher, err := fsnotify.NewWatcher()
	if err != nil {
		return
	}
	defer watcher.Close()

	watchedRoots := make(map[string]bool)
	syncRoots := func() {
		for _, root := range loadRegisteredRepoPaths() {
			if !watchedRoots[root] {
				if _, err := os.Stat(filepath.Join(root, ".wineguard")); err != nil {
					continue
				}
				_ = addRecursiveWatch(watcher, root)
				watchedRoots[root] = true
			}
		}
	}
	syncRoots()

	// Watch ~/.wineguard/ (for dynamic repos.json registration)
	regDir := filepath.Dir(RegistryPath())
	_ = os.MkdirAll(regDir, 0o700)
	_ = watcher.Add(regDir)
	regFileClean := filepath.Clean(RegistryPath())

	var mu sync.Mutex
	pending := make(map[string]map[string]bool) // repoRoot -> set of relPaths

	flushTicker := time.NewTicker(250 * time.Millisecond)
	defer flushTicker.Stop()
	rescanTicker := time.NewTicker(10 * time.Second)
	defer rescanTicker.Stop()

	for {
		select {
		case <-stopCh:
			return
		case <-rescanTicker.C:
			syncRoots()
		case <-flushTicker.C:
			mu.Lock()
			batch := pending
			pending = make(map[string]map[string]bool)
			mu.Unlock()

			for repoRoot := range batch {
				eng := state.NewEngine(repoRoot)
				_ = eng.RefreshIndex()
			}
		case ev, ok := <-watcher.Events:
			if !ok {
				return
			}
			if ev.Op&(fsnotify.Write|fsnotify.Create|fsnotify.Remove|fsnotify.Rename) == 0 {
				continue
			}
			if filepath.Clean(ev.Name) == regFileClean {
				syncRoots()
				continue
			}
			for root := range watchedRoots {
				rel, err := filepath.Rel(root, ev.Name)
				if err != nil || strings.HasPrefix(rel, "..") {
					continue
				}
				relSlash := filepath.ToSlash(rel)
				ignorePats := config.LoadIgnorePatterns(root)
				if config.ShouldIgnore(ignorePats, relSlash) {
					break
				}
				if ev.Op&fsnotify.Create != 0 {
					if info, sErr := os.Stat(ev.Name); sErr == nil && info.IsDir() {
						_ = addRecursiveWatch(watcher, ev.Name)
						_ = filepath.WalkDir(ev.Name, func(p string, d os.DirEntry, wErr error) error {
							if wErr != nil || d.IsDir() {
								return nil
							}
							if r, rErr := filepath.Rel(root, p); rErr == nil {
								rs := filepath.ToSlash(r)
								if !config.ShouldIgnore(ignorePats, rs) {
									mu.Lock()
									if pending[root] == nil {
										pending[root] = make(map[string]bool)
									}
									pending[root][rs] = true
									mu.Unlock()
								}
							}
							return nil
						})
						break
					}
				}
				mu.Lock()
				if pending[root] == nil {
					pending[root] = make(map[string]bool)
				}
				pending[root][relSlash] = true
				mu.Unlock()
				break
			}
		case <-watcher.Errors:
		}
	}
}

func loadRegisteredRepoPaths() []string {
	data, err := os.ReadFile(RegistryPath())
	if err != nil {
		return nil
	}
	var reg RepoRegistry
	if json.Unmarshal(data, &reg) != nil || reg.Repos == nil {
		return nil
	}
	var out []string
	for _, entry := range reg.Repos {
		if entry.AbsPath != "" {
			out = append(out, entry.AbsPath)
		}
	}
	return out
}

func addRecursiveWatch(w *fsnotify.Watcher, root string) error {
	ignorePatterns := config.LoadIgnorePatterns(root)
	return filepath.WalkDir(root, func(path string, d os.DirEntry, err error) error {
		if err != nil {
			return nil
		}
		if !d.IsDir() {
			return nil
		}
		if path != root {
			if rel, rErr := filepath.Rel(root, path); rErr == nil {
				if config.ShouldIgnore(ignorePatterns, filepath.ToSlash(rel)) {
					return filepath.SkipDir
				}
			}
		}
		return w.Add(path)
	})
}
