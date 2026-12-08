package state

import (
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

const packMagic = "WGPK"

type PackIndexEntry struct {
	Offset int64 `json:"offset"`
	Length int64 `json:"length"`
}

type PackIndex struct {
	Version int                       `json:"version"`
	Entries map[string]PackIndexEntry `json:"entries"`
}

func (e *Engine) packDir() string {
	return filepath.Join(e.objectsDir(), "pack")
}

// PackLooseObjectsUnlocked packs all loose objects in .wineguard/objects/??/*
// into .wineguard/objects/pack/pack-<sha256>.pack + .idx and prunes loose duplicates.
func (e *Engine) PackLooseObjectsUnlocked() (int, string, error) {
	dirEntries, err := os.ReadDir(e.objectsDir())
	if err != nil {
		return 0, "", err
	}

	type looseObj struct {
		hash string
		path string
		data []byte
	}
	var objs []looseObj
	for _, d := range dirEntries {
		if !d.IsDir() || len(d.Name()) != 2 {
			continue
		}
		subDir := filepath.Join(e.objectsDir(), d.Name())
		files, fErr := os.ReadDir(subDir)
		if fErr != nil {
			continue
		}
		for _, f := range files {
			if f.IsDir() {
				continue
			}
			fullHash := d.Name() + f.Name()
			p := filepath.Join(subDir, f.Name())
			raw, rErr := os.ReadFile(p)
			if rErr != nil {
				continue
			}
			objs = append(objs, looseObj{hash: fullHash, path: p, data: raw})
		}
	}

	if len(objs) == 0 {
		return 0, "", nil
	}
	sort.Slice(objs, func(i, j int) bool { return objs[i].hash < objs[j].hash })

	if err := os.MkdirAll(e.packDir(), 0o755); err != nil {
		return 0, "", err
	}

	tmpPack := filepath.Join(e.packDir(), "tmp.pack")
	f, err := os.OpenFile(tmpPack, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, 0o444)
	if err != nil {
		return 0, "", err
	}

	// Write 8-byte header: "WGPK" + uint32(1)
	if _, err := f.Write([]byte(packMagic)); err != nil {
		f.Close()
		return 0, "", err
	}
	if err := binary.Write(f, binary.BigEndian, uint32(1)); err != nil {
		f.Close()
		return 0, "", err
	}

	idx := PackIndex{Version: 1, Entries: make(map[string]PackIndexEntry, len(objs))}
	hasher := sha256.New()
	offset := int64(8)

	for _, o := range objs {
		n, wErr := f.Write(o.data)
		if wErr != nil {
			f.Close()
			return 0, "", wErr
		}
		hasher.Write(o.data)
		idx.Entries[o.hash] = PackIndexEntry{Offset: offset, Length: int64(n)}
		offset += int64(n)
	}
	if err := f.Sync(); err != nil {
		f.Close()
		return 0, "", err
	}
	if err := f.Close(); err != nil {
		return 0, "", err
	}

	packHash := hex.EncodeToString(hasher.Sum(nil))[:16]
	finalPack := filepath.Join(e.packDir(), fmt.Sprintf("pack-%s.pack", packHash))
	finalIdx := filepath.Join(e.packDir(), fmt.Sprintf("pack-%s.idx", packHash))
	tmpIdx := filepath.Join(e.packDir(), "tmp.idx")

	idxBytes, _ := json.Marshal(idx)
	if err := os.WriteFile(tmpIdx, idxBytes, 0o444); err != nil {
		return 0, "", err
	}
	if err := os.Rename(tmpPack, finalPack); err != nil {
		return 0, "", err
	}
	if err := os.Rename(tmpIdx, finalIdx); err != nil {
		return 0, "", err
	}

	// Verify every packed object can be read back and SHA-256 matches before pruning loose objects
	pf, err := os.Open(finalPack)
	if err != nil {
		return 0, "", fmt.Errorf("pack verify open failed: %w", err)
	}
	for expectedHash, pe := range idx.Entries {
		if _, sErr := pf.Seek(pe.Offset, io.SeekStart); sErr != nil {
			pf.Close()
			return 0, "", fmt.Errorf("pack verify seek failed for %s: %w", expectedHash, sErr)
		}
		comp := make([]byte, pe.Length)
		if _, rErr := io.ReadFull(pf, comp); rErr != nil {
			pf.Close()
			return 0, "", fmt.Errorf("pack verify read failed for %s: %w", expectedHash, rErr)
		}
		full, dErr := getZstdDec().DecodeAll(comp, nil)
		if dErr != nil {
			pf.Close()
			return 0, "", fmt.Errorf("pack verify zstd failed for %s: %w", expectedHash, dErr)
		}
		sum := sha256.Sum256(full)
		if hex.EncodeToString(sum[:]) != expectedHash {
			pf.Close()
			return 0, "", fmt.Errorf("pack verify sha256 mismatch for %s", expectedHash)
		}
	}
	pf.Close()

	// Prune loose objects now that all packed objects are verified
	for _, o := range objs {
		_ = os.Remove(o.path)
	}
	return len(objs), packHash, nil
}

func (e *Engine) readFromPackUnlocked(hash string) (string, []byte, bool, error) {
	entries, err := os.ReadDir(e.packDir())
	if err != nil {
		return "", nil, false, err
	}
	for _, ent := range entries {
		if ent.IsDir() || !strings.HasSuffix(ent.Name(), ".idx") {
			continue
		}
		idxPath := filepath.Join(e.packDir(), ent.Name())
		idxRaw, rErr := os.ReadFile(idxPath)
		if rErr != nil {
			continue
		}
		var idx PackIndex
		if json.Unmarshal(idxRaw, &idx) != nil || idx.Entries == nil {
			continue
		}

		var match PackIndexEntry
		found := false
		if pe, ok := idx.Entries[hash]; ok {
			match = pe
			found = true
		} else if len(hash) >= 4 && len(hash) < 64 {
			for k, pe := range idx.Entries {
				if strings.HasPrefix(k, hash) {
					match = pe
					found = true
					break
				}
			}
		}
		if !found {
			continue
		}

		packPath := strings.TrimSuffix(idxPath, ".idx") + ".pack"
		pf, oErr := os.Open(packPath)
		if oErr != nil {
			continue
		}
		if _, sErr := pf.Seek(match.Offset, io.SeekStart); sErr != nil {
			pf.Close()
			continue
		}
		compressed := make([]byte, match.Length)
		_, rErr = io.ReadFull(pf, compressed)
		pf.Close()
		if rErr != nil {
			continue
		}
		full, dErr := getZstdDec().DecodeAll(compressed, nil)
		if dErr != nil {
			return "", nil, true, dErr
		}
		nul := -1
		for i, b := range full {
			if b == 0 {
				nul = i
				break
			}
		}
		if nul < 0 {
			return "", nil, true, fmt.Errorf("corrupt packed object %s", hash)
		}
		parts := strings.SplitN(string(full[:nul]), " ", 2)
		return parts[0], full[nul+1:], true, nil
	}
	return "", nil, false, os.ErrNotExist
}

func (e *Engine) objectExistsUnlocked(hash string) bool {
	if _, err := os.Stat(e.objectPath(hash)); err == nil {
		return true
	}
	entries, err := os.ReadDir(e.packDir())
	if err != nil {
		return false
	}
	for _, ent := range entries {
		if ent.IsDir() || !strings.HasSuffix(ent.Name(), ".idx") {
			continue
		}
		raw, rErr := os.ReadFile(filepath.Join(e.packDir(), ent.Name()))
		if rErr != nil {
			continue
		}
		var idx PackIndex
		if json.Unmarshal(raw, &idx) == nil && idx.Entries != nil {
			if _, ok := idx.Entries[hash]; ok {
				return true
			}
		}
	}
	return false
}
