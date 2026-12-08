package daemon

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"runtime"
	"strings"
	"time"
)

// PromptOSApproval displays a native OS confirmation dialog for ESCALATE rules.
func PromptOSApproval(ctx context.Context, ruleID, message, target string) (bool, bool) {
	if os.Getenv("WINEGUARD_NO_OS_PROMPT") == "1" {
		return false, false
	}
	promptText := fmt.Sprintf("Wineguard Approval Required [%s]: %s\nTarget: %s\n\nAllow this action?", ruleID, message, target)

	switch runtime.GOOS {
	case "darwin":
		waitSecs := int(timeUntil(ctx).Seconds())
		if waitSecs < 1 {
			waitSecs = 1
		}
		script := fmt.Sprintf(
			`display dialog %q with title "Wineguard Guardrail" buttons {"Reject", "Allow"} default button "Reject" giving up after %d`,
			promptText, waitSecs,
		)
		cmd := exec.CommandContext(ctx, "osascript", "-e", script)
		out, err := cmd.CombinedOutput()
		s := string(out)
		if strings.Contains(s, "button returned:Allow") {
			return true, true
		}
		if strings.Contains(s, "button returned:Reject") || strings.Contains(s, "-128") || strings.Contains(s, "User canceled") {
			return false, true
		}
		if strings.Contains(s, "gave up:true") || err != nil {
			return false, false
		}
		return false, false

	case "linux":
		if _, err := exec.LookPath("zenity"); err == nil {
			cmd := exec.CommandContext(ctx, "zenity", "--question", "--title=Wineguard Guardrail", "--text="+promptText)
			err := cmd.Run()
			return err == nil, true
		}
		if _, err := exec.LookPath("kdialog"); err == nil {
			cmd := exec.CommandContext(ctx, "kdialog", "--title", "Wineguard Guardrail", "--yesno", promptText)
			err := cmd.Run()
			return err == nil, true
		}
		return false, false

	case "windows":
		ps := fmt.Sprintf(
			`Add-Type -AssemblyName PresentationFramework; $r = [System.Windows.MessageBox]::Show(%q, 'Wineguard Guardrail', 'YesNo', 'Warning'); if ($r -eq 'Yes') { exit 0 } else { exit 1 }`,
			promptText,
		)
		cmd := exec.CommandContext(ctx, "powershell", "-NoProfile", "-Command", ps)
		err := cmd.Run()
		return err == nil, true

	default:
		return false, false
	}
}

func timeUntil(ctx context.Context) time.Duration {
	if dl, ok := ctx.Deadline(); ok {
		d := time.Until(dl)
		if d > 0 {
			return d
		}
	}
	return 60 * time.Second
}
