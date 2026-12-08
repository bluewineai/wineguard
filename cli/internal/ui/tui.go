package ui

import (
	"fmt"
	"os"
	"os/signal"
	"strings"
	"syscall"

	"golang.org/x/term"
)

type TUIStep struct {
	ID       uint64
	Tool     string
	Target   string
	Decision string
	Branch   string
}

type TUICallbacks struct {
	LoadPreview func(stepID uint64) string
	OnUndo      func(stepID uint64) string
	OnPatchUndo func(stepID uint64) string
	OnRewind    func(stepID uint64) string
}

// RunTUI launches a responsive split-pane interactive step browser using raw ANSI terminal mode.
func RunTUI(steps []TUIStep, cb TUICallbacks) error {
	if len(steps) == 0 {
		return fmt.Errorf("no steps recorded yet")
	}
	fd := int(os.Stdin.Fd())
	if !term.IsTerminal(fd) {
		return fmt.Errorf("interactive TUI requires a TTY terminal")
	}
	oldState, err := term.MakeRaw(fd)
	if err != nil {
		return err
	}
	restore := func() {
		_ = term.Restore(fd, oldState)
		fmt.Print("\033[?1049l\033[?25h")
	}
	defer restore()

	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, os.Interrupt, syscall.SIGTERM)
	defer signal.Stop(sigCh)
	go func() {
		if _, ok := <-sigCh; ok {
			restore()
			os.Exit(0)
		}
	}()

	fmt.Print("\033[?1049h\033[2J\033[H\033[?25l")

	filter := ""
	filtering := false
	showHelp := false
	focusPreview := false
	selected := len(steps) - 1
	previewScroll := 0
	statusMsg := "j/k: move  Tab: pane  u: undo  p: patch-undo  r: rewind  /: filter  ?: help  q: quit"
	overridePreview := ""

	filteredSteps := func() []TUIStep {
		if filter == "" {
			return steps
		}
		q := strings.ToLower(filter)
		var out []TUIStep
		for _, s := range steps {
			if strings.Contains(strings.ToLower(s.Target), q) ||
				strings.Contains(strings.ToLower(s.Tool), q) ||
				strings.Contains(strings.ToLower(s.Decision), q) ||
				strings.Contains(strings.ToLower(s.Branch), q) {
				out = append(out, s)
			}
		}
		return out
	}

	render := func() {
		w, h, err := term.GetSize(fd)
		if err != nil || w <= 0 {
			w, h = 110, 32
		}
		list := filteredSteps()
		if selected >= len(list) {
			selected = len(list) - 1
		}
		if selected < 0 {
			selected = 0
		}

		var out strings.Builder
		out.WriteString("\033[H\033[2J")
		paneLabel := "STEPS"
		if focusPreview {
			paneLabel = "PREVIEW"
		}
		header := fmt.Sprintf(" WINEGUARD TUI [%s] (%d steps) ", paneLabel, len(list))
		if filter != "" {
			header += fmt.Sprintf("[filter: %s] ", filter)
		}
		out.WriteString("\033[7m" + padTrim(header, w) + "\033[0m\r\n")

		if showHelp {
			helpLines := []string{
				"  Keybindings:",
				"    j / Down     Move down (or scroll preview)",
				"    k / Up       Move up (or scroll preview)",
				"    Tab          Switch focus between Steps and Preview",
				"    u            3-way undo selected step",
				"    p            Interactive hunk-by-hunk undo (-p)",
				"    r            Rewind workspace & DB to selected step",
				"    /            Filter steps by tool, target, branch, or verdict",
				"    ?            Toggle this help overlay",
				"    q / Ctrl-C   Quit",
			}
			for _, l := range helpLines {
				out.WriteString(padTrim(l, w) + "\r\n")
			}
			out.WriteString(fmt.Sprintf("\033[%d;1H\033[7m%s\033[0m", h, padTrim(" Press ? or Esc to close help", w)))
			fmt.Print(out.String())
			return
		}

		preview := overridePreview
		if preview == "" && len(list) > 0 && cb.LoadPreview != nil {
			preview = cb.LoadPreview(list[selected].ID)
		}
		previewLines := strings.Split(preview, "\n")
		if previewScroll >= len(previewLines) {
			previewScroll = len(previewLines) - 1
		}
		if previewScroll < 0 {
			previewScroll = 0
		}

		bodyH := h - 2
		if bodyH < 4 {
			bodyH = 4
		}

		if w >= 100 {
			// Side-by-side split pane
			leftW := w * 42 / 100
			rightW := w - leftW - 1
			start := 0
			if selected >= bodyH {
				start = selected - bodyH + 1
			}
			for row := 0; row < bodyH; row++ {
				leftStr := ""
				idx := start + row
				if idx < len(list) {
					s := list[idx]
					line := fmt.Sprintf(" #%-3d [%s] %-9s %-10s %s", s.ID, s.Branch, s.Decision, s.Tool, s.Target)
					if idx == selected {
						leftStr = "\033[7m" + padRight(padTrim(line, leftW), leftW) + "\033[0m"
					} else {
						leftStr = padRight(padTrim(line, leftW), leftW)
					}
				} else {
					leftStr = strings.Repeat(" ", leftW)
				}

				rightStr := ""
				pIdx := previewScroll + row
				if pIdx < len(previewLines) {
					l := strings.ReplaceAll(previewLines[pIdx], "\r", "")
					rightStr = padTrim(l, rightW)
				}
				out.WriteString(leftStr + "│" + rightStr + "\r\n")
			}
		} else {
			// Stacked top/bottom split pane
			listRows := bodyH / 3
			if listRows < 4 {
				listRows = 4
			}
			start := 0
			if selected >= listRows {
				start = selected - listRows + 1
			}
			end := start + listRows
			if end > len(list) {
				end = len(list)
			}
			for i := start; i < end; i++ {
				s := list[i]
				line := fmt.Sprintf(" #%-3d [%s] %-9s %-10s %s", s.ID, s.Branch, s.Decision, s.Tool, s.Target)
				if i == selected {
					out.WriteString("\033[7m" + padTrim(line, w) + "\033[0m\r\n")
				} else {
					out.WriteString(padTrim(line, w) + "\r\n")
				}
			}
			out.WriteString(strings.Repeat("─", w) + "\r\n")
			avail := bodyH - (end - start) - 1
			for i := 0; i < avail && previewScroll+i < len(previewLines); i++ {
				l := strings.ReplaceAll(previewLines[previewScroll+i], "\r", "")
				out.WriteString(padTrim(l, w) + "\r\n")
			}
		}

		footer := statusMsg
		if filtering {
			footer = "/" + filter + "_"
		}
		out.WriteString(fmt.Sprintf("\033[%d;1H\033[7m%s\033[0m", h, padTrim(" "+footer, w)))
		fmt.Print(out.String())
	}

	buf := make([]byte, 8)
	for {
		render()
		n, err := os.Stdin.Read(buf)
		if err != nil || n == 0 {
			break
		}
		b := buf[:n]

		if filtering {
			if b[0] == '\r' || b[0] == '\n' || b[0] == 27 {
				filtering = false
				continue
			}
			if b[0] == 127 || b[0] == 8 {
				if len(filter) > 0 {
					filter = filter[:len(filter)-1]
				}
				continue
			}
			if b[0] >= 32 && b[0] < 127 {
				filter += string(b[0])
			}
			continue
		}

		if showHelp {
			if b[0] == '?' || b[0] == 27 || b[0] == 'q' {
				showHelp = false
			}
			continue
		}

		overridePreview = ""
		list := filteredSteps()
		switch {
		case b[0] == 'q' || b[0] == 3:
			return nil
		case b[0] == '?':
			showHelp = true
		case b[0] == '\t':
			focusPreview = !focusPreview
		case b[0] == 'j' || (n == 3 && b[0] == 27 && b[1] == '[' && b[2] == 'B'):
			if focusPreview {
				previewScroll++
			} else if selected < len(list)-1 {
				selected++
				previewScroll = 0
			}
		case b[0] == 'k' || (n == 3 && b[0] == 27 && b[1] == '[' && b[2] == 'A'):
			if focusPreview {
				if previewScroll > 0 {
					previewScroll--
				}
			} else if selected > 0 {
				selected--
				previewScroll = 0
			}
		case b[0] == '/':
			filtering = true
			filter = ""
		case b[0] == 'u' && len(list) > 0 && cb.OnUndo != nil:
			statusMsg = cb.OnUndo(list[selected].ID)
		case b[0] == 'p' && len(list) > 0 && cb.OnPatchUndo != nil:
			restore()
			statusMsg = cb.OnPatchUndo(list[selected].ID)
			oldState, _ = term.MakeRaw(fd)
			fmt.Print("\033[?1049h\033[?25l")
		case b[0] == 'r' && len(list) > 0 && cb.OnRewind != nil:
			statusMsg = cb.OnRewind(list[selected].ID)
		}
	}
	return nil
}

func padTrim(s string, w int) string {
	if len(s) > w && !strings.Contains(s, "\033") {
		return s[:w]
	}
	return s
}

func padRight(s string, w int) string {
	if strings.Contains(s, "\033") || len(s) >= w {
		return s
	}
	return s + strings.Repeat(" ", w-len(s))
}
