package ui

import (
	"os"
	"regexp"
	"strings"
	"unicode/utf8"

	"golang.org/x/term"
)

var ansiCSIRe = regexp.MustCompile(`\x1b\[[0-9;]*m`)

func visibleLen(s string) int {
	plain := ansiCSIRe.ReplaceAllString(s, "")
	return utf8.RuneCountInString(plain)
}

func truncatePlain(s string, max int) string {
	if max <= 0 {
		return ""
	}
	if visibleLen(s) <= max {
		return s
	}
	plain := ansiCSIRe.ReplaceAllString(s, "")
	runes := []rune(plain)
	if max <= 1 {
		return string(runes[:max])
	}
	if len(runes) > max-1 {
		return string(runes[:max-1]) + "…"
	}
	return plain
}

func padCell(s string, width int, rightAlign bool) string {
	s = truncatePlain(s, width)
	vlen := visibleLen(s)
	if vlen >= width {
		return s
	}
	pad := strings.Repeat(" ", width-vlen)
	if rightAlign {
		return pad + s
	}
	return s + pad
}

func termWidth() int {
	w, _, err := term.GetSize(int(os.Stdout.Fd()))
	if err != nil || w <= 0 {
		return 100
	}
	return w
}

// RenderTable renders headers and rows in a crisp, ANSI-aware Unicode table
// with optional right-aligned numeric columns and terminal-width fitting.
func RenderTable(headers []string, rows [][]string, rightAlign map[int]bool) string {
	if len(headers) == 0 {
		return ""
	}
	cols := len(headers)
	widths := make([]int, cols)
	for i, h := range headers {
		widths[i] = visibleLen(h)
	}
	for _, r := range rows {
		for i := 0; i < cols && i < len(r); i++ {
			if l := visibleLen(r[i]); l > widths[i] {
				widths[i] = l
			}
		}
	}

	// Fit total width within terminal width by trimming the widest last/text column
	maxW := termWidth()
	totalW := 1
	for _, w := range widths {
		totalW += w + 3
	}
	if totalW > maxW && cols > 0 {
		excess := totalW - maxW
		last := cols - 1
		if widths[last]-excess >= 10 {
			widths[last] -= excess
		} else if widths[last] > 12 {
			widths[last] = 12
		}
	}

	border := func(left, mid, right, fill string) string {
		var parts []string
		for _, w := range widths {
			parts = append(parts, strings.Repeat(fill, w+2))
		}
		return Muted(left + strings.Join(parts, mid) + right)
	}

	var b strings.Builder
	b.WriteString(border("┌", "┬", "┐", "─"))
	b.WriteByte('\n')

	// Header row
	b.WriteString(Muted("│"))
	for i, h := range headers {
		b.WriteByte(' ')
		b.WriteString(Bold(padCell(h, widths[i], rightAlign != nil && rightAlign[i])))
		b.WriteByte(' ')
		b.WriteString(Muted("│"))
	}
	b.WriteByte('\n')
	b.WriteString(border("├", "┼", "┤", "─"))
	b.WriteByte('\n')

	for _, r := range rows {
		b.WriteString(Muted("│"))
		for i := 0; i < cols; i++ {
			val := ""
			if i < len(r) {
				val = r[i]
			}
			b.WriteByte(' ')
			b.WriteString(padCell(val, widths[i], rightAlign != nil && rightAlign[i]))
			b.WriteByte(' ')
			b.WriteString(Muted("│"))
		}
		b.WriteByte('\n')
	}

	b.WriteString(border("└", "┴", "┘", "─"))
	return b.String()
}

// RenderKeyValueBox renders a clean two-column key/value summary box.
func RenderKeyValueBox(title string, pairs [][2]string) string {
	keyW := 0
	valW := 0
	for _, p := range pairs {
		if l := visibleLen(p[0]); l > keyW {
			keyW = l
		}
		if l := visibleLen(p[1]); l > valW {
			valW = l
		}
	}
	maxVal := termWidth() - keyW - 7
	if maxVal > 20 && valW > maxVal {
		valW = maxVal
	}
	if visibleLen(title) > keyW+valW+3 {
		valW = visibleLen(title) - keyW - 3
	}
	innerW := keyW + valW + 5

	var b strings.Builder
	b.WriteString(Muted("┌" + strings.Repeat("─", innerW) + "┐\n"))
	b.WriteString(Muted("│ ") + Bold(padCell(title, innerW-2, false)) + Muted(" │\n"))
	b.WriteString(Muted("├" + strings.Repeat("─", innerW) + "┤\n"))
	for _, p := range pairs {
		b.WriteString(Muted("│ ") + Muted(padCell(p[0], keyW, false)) + Muted(" : ") + padCell(p[1], valW, false) + Muted(" │\n"))
	}
	b.WriteString(Muted("└" + strings.Repeat("─", innerW) + "┘"))
	return b.String()
}
