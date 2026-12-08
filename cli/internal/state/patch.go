package state

import (
	"fmt"
	"strings"
)

type DiffHunk struct {
	OldStart int
	OldCount int
	NewStart int
	NewCount int
	Lines    []string // prefixed with ' ', '-', '+'
}

func splitLinesPreserve(s string) []string {
	if s == "" {
		return nil
	}
	s = strings.ReplaceAll(s, "\r\n", "\n")
	lines := strings.Split(s, "\n")
	if len(lines) > 0 && lines[len(lines)-1] == "" {
		lines = lines[:len(lines)-1]
	}
	return lines
}

type editOp struct {
	kind byte // ' ', '-', '+'
	line string
}

// computeLineEdits computes minimal line edits using Eugene Myers' O((N+M)D) diff algorithm.
func computeLineEdits(oldLines, newLines []string) []editOp {
	n, m := len(oldLines), len(newLines)
	if n == 0 && m == 0 {
		return nil
	}
	if n == 0 {
		ops := make([]editOp, m)
		for j, l := range newLines {
			ops[j] = editOp{'+', l}
		}
		return ops
	}
	if m == 0 {
		ops := make([]editOp, n)
		for i, l := range oldLines {
			ops[i] = editOp{'-', l}
		}
		return ops
	}

	maxD := n + m
	offset := maxD
	v := make([]int, 2*maxD+1)
	trace := make([][]int, 0, 32)

	found := false
	for d := 0; d <= maxD; d++ {
		snap := make([]int, len(v))
		copy(snap, v)
		trace = append(trace, snap)

		for k := -d; k <= d; k += 2 {
			var x int
			if k == -d || (k != d && v[offset+k-1] < v[offset+k+1]) {
				x = v[offset+k+1]
			} else {
				x = v[offset+k-1] + 1
			}
			y := x - k
			for x < n && y < m && oldLines[x] == newLines[y] {
				x++
				y++
			}
			v[offset+k] = x
			if x >= n && y >= m {
				found = true
				break
			}
		}
		if found {
			break
		}
	}

	// Backtrack through Myers trace to reconstruct edit script in reverse
	var revOps []editOp
	x, y := n, m
	for d := len(trace) - 1; d >= 0; d-- {
		prevV := trace[d]
		k := x - y
		var prevK int
		if k == -d || (k != d && prevV[offset+k-1] < prevV[offset+k+1]) {
			prevK = k + 1
		} else {
			prevK = k - 1
		}
		prevX := prevV[offset+prevK]
		prevY := prevX - prevK

		for x > prevX && y > prevY {
			x--
			y--
			revOps = append(revOps, editOp{' ', oldLines[x]})
		}
		if d > 0 {
			if x == prevX {
				y--
				revOps = append(revOps, editOp{'+', newLines[y]})
			} else {
				x--
				revOps = append(revOps, editOp{'-', oldLines[x]})
			}
		}
	}

	// Reverse revOps
	for i, j := 0, len(revOps)-1; i < j; i, j = i+1, j-1 {
		revOps[i], revOps[j] = revOps[j], revOps[i]
	}
	return revOps
}

func BuildHunks(oldText, newText string) []DiffHunk {
	oldLines := splitLinesPreserve(oldText)
	newLines := splitLinesPreserve(newText)
	ops := computeLineEdits(oldLines, newLines)

	const ctxLines = 3
	var hunks []DiffHunk
	oldLineNo, newLineNo := 1, 1

	type indexedOp struct {
		op    editOp
		oldNo int
		newNo int
	}
	var idxOps []indexedOp
	for _, op := range ops {
		idxOps = append(idxOps, indexedOp{op: op, oldNo: oldLineNo, newNo: newLineNo})
		switch op.kind {
		case ' ':
			oldLineNo++
			newLineNo++
		case '-':
			oldLineNo++
		case '+':
			newLineNo++
		}
	}

	i := 0
	for i < len(idxOps) {
		if idxOps[i].op.kind == ' ' {
			i++
			continue
		}
		start := i - ctxLines
		if start < 0 {
			start = 0
		}
		end := i
		for end < len(idxOps) {
			if idxOps[end].op.kind != ' ' {
				end++
				continue
			}
			// Look ahead to see if another change is within 2*ctxLines
			nextChange := -1
			for k := end; k < len(idxOps) && k <= end+2*ctxLines; k++ {
				if idxOps[k].op.kind != ' ' {
					nextChange = k
					break
				}
			}
			if nextChange >= 0 {
				end = nextChange
			} else {
				end += ctxLines
				if end > len(idxOps) {
					end = len(idxOps)
				}
				break
			}
		}

		h := DiffHunk{
			OldStart: idxOps[start].oldNo,
			NewStart: idxOps[start].newNo,
		}
		for k := start; k < end; k++ {
			op := idxOps[k].op
			h.Lines = append(h.Lines, string(op.kind)+op.line)
			switch op.kind {
			case ' ':
				h.OldCount++
				h.NewCount++
			case '-':
				h.OldCount++
			case '+':
				h.NewCount++
			}
		}
		hunks = append(hunks, h)
		i = end
	}
	return hunks
}

func UnifiedDiff(filePath, oldText, newText string) string {
	hunks := BuildHunks(oldText, newText)
	if len(hunks) == 0 {
		return ""
	}
	var b strings.Builder
	fmt.Fprintf(&b, "--- a/%s\n+++ b/%s\n", filePath, filePath)
	for _, h := range hunks {
		fmt.Fprintf(&b, "@@ -%d,%d +%d,%d @@\n", h.OldStart, h.OldCount, h.NewStart, h.NewCount)
		for _, l := range h.Lines {
			b.WriteString(l)
			b.WriteByte('\n')
		}
	}
	return strings.TrimRight(b.String(), "\n")
}

// Merge3Way performs a 3-way line-level merge of `current` and `target` against `base`.
// Returns merged text and true if a conflict occurred (writing conflict markers).
func Merge3Way(current, base, target, labelCurrent, labelTarget string) (string, bool) {
	if current == base {
		return target, false
	}
	if target == base {
		return current, false
	}
	if current == target {
		return current, false
	}

	baseLines := splitLinesPreserve(base)
	curLines := splitLinesPreserve(current)
	tgtLines := splitLinesPreserve(target)

	curHunks := computeLineRegions(baseLines, curLines)
	tgtHunks := computeLineRegions(baseLines, tgtLines)

	var out []string
	hasConflict := false
	bi, ci, ti := 0, 0, 0

	for bi < len(baseLines) || ci < len(curHunks) || ti < len(tgtHunks) {
		var nextCur *lineRegion
		if ci < len(curHunks) {
			nextCur = &curHunks[ci]
		}
		var nextTgt *lineRegion
		if ti < len(tgtHunks) {
			nextTgt = &tgtHunks[ti]
		}

		if nextCur == nil && nextTgt == nil {
			out = append(out, baseLines[bi:]...)
			break
		}

		// Both have changes starting at or overlapping the same base region
		if nextCur != nil && nextTgt != nil && regionsOverlap(*nextCur, *nextTgt) {
			minStart := nextCur.baseStart
			if nextTgt.baseStart < minStart {
				minStart = nextTgt.baseStart
			}
			for bi < minStart {
				out = append(out, baseLines[bi])
				bi++
			}
			maxEnd := nextCur.baseEnd
			if nextTgt.baseEnd > maxEnd {
				maxEnd = nextTgt.baseEnd
			}

			// If identical replacement, no conflict
			if equalStringSlices(nextCur.replacement, nextTgt.replacement) && nextCur.baseStart == nextTgt.baseStart && nextCur.baseEnd == nextTgt.baseEnd {
				out = append(out, nextCur.replacement...)
			} else {
				hasConflict = true
				out = append(out, "<<<<<<< "+labelCurrent)
				out = append(out, nextCur.replacement...)
				out = append(out, "=======")
				out = append(out, nextTgt.replacement...)
				out = append(out, ">>>>>>> "+labelTarget)
			}
			bi = maxEnd
			ci++
			ti++
			continue
		}

		// Apply whichever region comes first in base
		useCur := nextCur != nil && (nextTgt == nil || nextCur.baseStart < nextTgt.baseStart)
		if useCur {
			for bi < nextCur.baseStart {
				out = append(out, baseLines[bi])
				bi++
			}
			out = append(out, nextCur.replacement...)
			bi = nextCur.baseEnd
			ci++
		} else {
			for bi < nextTgt.baseStart {
				out = append(out, baseLines[bi])
				bi++
			}
			out = append(out, nextTgt.replacement...)
			bi = nextTgt.baseEnd
			ti++
		}
	}

	if len(out) == 0 {
		return "", hasConflict
	}
	return strings.Join(out, "\n") + "\n", hasConflict
}

type lineRegion struct {
	baseStart   int
	baseEnd     int
	replacement []string
}

func regionsOverlap(a, b lineRegion) bool {
	if a.baseStart == a.baseEnd && b.baseStart == b.baseEnd {
		return a.baseStart == b.baseStart
	}
	return a.baseStart < b.baseEnd && b.baseStart < a.baseEnd
}

func computeLineRegions(base, modified []string) []lineRegion {
	ops := computeLineEdits(base, modified)
	var regions []lineRegion
	bi := 0
	i := 0
	for i < len(ops) {
		if ops[i].kind == ' ' {
			bi++
			i++
			continue
		}
		reg := lineRegion{baseStart: bi}
		for i < len(ops) && ops[i].kind != ' ' {
			if ops[i].kind == '-' {
				bi++
			} else {
				reg.replacement = append(reg.replacement, ops[i].line)
			}
			i++
		}
		reg.baseEnd = bi
		regions = append(regions, reg)
	}
	return regions
}

func equalStringSlices(a, b []string) bool {
	if len(a) != len(b) {
		return false
	}
	for i := range a {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}

// SplitHunk splits a DiffHunk into smaller atomic hunks wherever context lines separate changes.
func SplitHunk(h DiffHunk) []DiffHunk {
	var groups [][]string
	var cur []string
	hasChange := false
	for _, l := range h.Lines {
		if len(l) == 0 {
			continue
		}
		if l[0] == ' ' {
			if hasChange {
				cur = append(cur, l)
				groups = append(groups, cur)
				cur = []string{l}
				hasChange = false
			} else {
				cur = append(cur, l)
			}
		} else {
			hasChange = true
			cur = append(cur, l)
		}
	}
	if hasChange && len(cur) > 0 {
		groups = append(groups, cur)
	}
	if len(groups) <= 1 {
		return []DiffHunk{h}
	}

	var out []DiffHunk
	oldPos := h.OldStart
	newPos := h.NewStart
	for _, g := range groups {
		oc, nc := 0, 0
		for _, l := range g {
			switch l[0] {
			case ' ':
				oc++
				nc++
			case '-':
				oc++
			case '+':
				nc++
			}
		}
		out = append(out, DiffHunk{
			OldStart: oldPos,
			OldCount: oc,
			NewStart: newPos,
			NewCount: nc,
			Lines:    g,
		})
		oldPos += oc
		newPos += nc
	}
	return out
}

// ApplySelectedHunks applies only the chosen DiffHunks to oldText.
func ApplySelectedHunks(oldText string, hunks []DiffHunk) string {
	if len(hunks) == 0 {
		return oldText
	}
	oldLines := splitLinesPreserve(oldText)
	var out []string
	cursor := 0 // 0-based index into oldLines
	for _, h := range hunks {
		startIdx := h.OldStart - 1
		if startIdx < 0 {
			startIdx = 0
		}
		if startIdx > len(oldLines) {
			startIdx = len(oldLines)
		}
		for cursor < startIdx {
			out = append(out, oldLines[cursor])
			cursor++
		}
		for _, l := range h.Lines {
			if len(l) == 0 {
				continue
			}
			switch l[0] {
			case ' ':
				if cursor < len(oldLines) {
					out = append(out, oldLines[cursor])
					cursor++
				}
			case '-':
				if cursor < len(oldLines) {
					cursor++
				}
			case '+':
				out = append(out, l[1:])
			}
		}
	}
	for cursor < len(oldLines) {
		out = append(out, oldLines[cursor])
		cursor++
	}
	if len(out) == 0 {
		return ""
	}
	return strings.Join(out, "\n") + "\n"
}
