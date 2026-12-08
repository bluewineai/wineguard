package ui

import (
	"fmt"
	"os"
	"os/exec"
	"strings"
)

func isStdoutTTY() bool {
	fi, err := os.Stdout.Stat()
	if err != nil {
		return false
	}
	return (fi.Mode() & os.ModeCharDevice) != 0
}

// PrintPaged writes output through $PAGER (default `less -FRX`) when stdout is a TTY
// and output exceeds terminal height, unless noPager is true.
func PrintPaged(output string, noPager bool) {
	if noPager || !isStdoutTTY() || strings.Count(output, "\n") < 24 {
		fmt.Println(output)
		return
	}
	pager := strings.TrimSpace(os.Getenv("PAGER"))
	if pager == "" {
		pager = "less -FRX"
	}
	parts := strings.Fields(pager)
	if len(parts) == 0 {
		fmt.Println(output)
		return
	}
	cmd := exec.Command(parts[0], parts[1:]...)
	cmd.Stdin = strings.NewReader(output + "\n")
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if err := cmd.Run(); err != nil {
		fmt.Println(output)
	}
}
