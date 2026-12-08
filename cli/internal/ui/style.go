package ui

import (
	"os"
	"strings"

	"golang.org/x/term"
)

func colorEnabled() bool {
	if os.Getenv("NO_COLOR") != "" || os.Getenv("TERM") == "dumb" {
		return false
	}
	return term.IsTerminal(int(os.Stdout.Fd()))
}

func wrap(code, text string) string {
	if !colorEnabled() || text == "" {
		return text
	}
	return "\033[" + code + "m" + text + "\033[0m"
}

func Bold(text string) string  { return wrap("1", text) }
func Muted(text string) string { return wrap("38;2;113;113;122", text) }
func Green(text string) string { return wrap("38;2;34;197;94", text) }
func Amber(text string) string { return wrap("38;2;245;158;11", text) }
func Rose(text string) string  { return wrap("38;2;239;68;68", text) }
func Cyan(text string) string  { return wrap("38;2;6;182;212", text) }

func FormatDiff(diff string) string {
	if !colorEnabled() || diff == "" {
		return diff
	}
	lines := strings.Split(diff, "\n")
	for i := 0; i < len(lines); i++ {
		line := lines[i]
		switch {
		case strings.HasPrefix(line, "+++") || strings.HasPrefix(line, "---") || strings.HasPrefix(line, "rename "):
			lines[i] = wrap("1", line)
		case strings.HasPrefix(line, "@@"):
			lines[i] = Cyan(line)
		case strings.HasPrefix(line, "-") && i+1 < len(lines) && strings.HasPrefix(lines[i+1], "+") && !strings.HasPrefix(lines[i+1], "+++"):
			oldBody := line[1:]
			newBody := lines[i+1][1:]
			lines[i], lines[i+1] = highlightIntraLine(oldBody, newBody)
			i++
		case strings.HasPrefix(line, "+"):
			lines[i] = Green(line)
		case strings.HasPrefix(line, "-"):
			lines[i] = Rose(line)
		}
	}
	return strings.Join(lines, "\n")
}

func tokenizeDiffWords(s string) []string {
	var tokens []string
	i := 0
	for i < len(s) {
		c := s[i]
		if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' {
			j := i + 1
			for j < len(s) {
				cj := s[j]
				if (cj >= 'a' && cj <= 'z') || (cj >= 'A' && cj <= 'Z') || (cj >= '0' && cj <= '9') || cj == '_' {
					j++
				} else {
					break
				}
			}
			tokens = append(tokens, s[i:j])
			i = j
		} else if c == ' ' || c == '\t' {
			j := i + 1
			for j < len(s) && (s[j] == ' ' || s[j] == '\t') {
				j++
			}
			tokens = append(tokens, s[i:j])
			i = j
		} else {
			tokens = append(tokens, s[i:i+1])
			i++
		}
	}
	return tokens
}

func highlightIntraLine(oldBody, newBody string) (string, string) {
	oldTok := tokenizeDiffWords(oldBody)
	newTok := tokenizeDiffWords(newBody)
	m, n := len(oldTok), len(newTok)
	dp := make([][]int, m+1)
	for i := range dp {
		dp[i] = make([]int, n+1)
	}
	for i := m - 1; i >= 0; i-- {
		for j := n - 1; j >= 0; j-- {
			if oldTok[i] == newTok[j] {
				dp[i][j] = dp[i+1][j+1] + 1
			} else if dp[i+1][j] >= dp[i][j+1] {
				dp[i][j] = dp[i+1][j]
			} else {
				dp[i][j] = dp[i][j+1]
			}
		}
	}

	var oldOut, newOut strings.Builder
	oldOut.WriteString(Rose("-"))
	newOut.WriteString(Green("+"))
	i, j := 0, 0
	for i < m && j < n {
		if oldTok[i] == newTok[j] {
			oldOut.WriteString(Rose(oldTok[i]))
			newOut.WriteString(Green(newTok[j]))
			i++
			j++
		} else if dp[i+1][j] >= dp[i][j+1] {
			oldOut.WriteString(wrap("48;2;127;29;29;38;2;254;226;226;1", oldTok[i]))
			i++
		} else {
			newOut.WriteString(wrap("48;2;20;83;45;38;2;220;252;231;1", newTok[j]))
			j++
		}
	}
	for i < m {
		oldOut.WriteString(wrap("48;2;127;29;29;38;2;254;226;226;1", oldTok[i]))
		i++
	}
	for j < n {
		newOut.WriteString(wrap("48;2;20;83;45;38;2;220;252;231;1", newTok[j]))
		j++
	}
	return oldOut.String(), newOut.String()
}

func Pill(status string) string {
	s := strings.ToUpper(strings.TrimSpace(status))
	switch s {
	case "ALLOW", "ALLOWED", "ENFORCE", "VALID", "ONLINE", "ACTIVE", "PASS", "FIXED":
		return wrap("38;2;34;197;94;1", s)
	case "MONITOR", "WARN", "WARNED", "CONFIRM", "ESCALATED":
		return wrap("38;2;245;158;11;1", s)
	case "BLOCK", "BLOCKED", "DENY", "REVOKED", "FAIL", "OFFLINE":
		return wrap("38;2;239;68;68;1", s)
	case "UNDO", "REWIND", "REWOUND", "UNRESTRICTED":
		return wrap("38;2;6;182;212;1", s)
	default:
		return s
	}
}
