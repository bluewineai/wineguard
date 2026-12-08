package cli

import (
	"fmt"
	"os"

	"github.com/spf13/cobra"

	"wineguard/cli/internal/state"
	"wineguard/cli/internal/ui"
)

func runInteractiveTUI() error {
	rootDir := repoRoot()
	eng := state.NewEngine(rootDir)
	records, err := eng.ReadJournal()
	if err != nil {
		return err
	}
	var steps []ui.TUIStep
	for _, r := range records {
		steps = append(steps, ui.TUIStep{
			ID:       uint64(r.StepID),
			Tool:     r.Tool,
			Target:   r.Target,
			Decision: string(r.Decision),
			Branch:   r.Branch,
		})
	}
	return ui.RunTUI(steps, ui.TUICallbacks{
		LoadPreview: func(stepID uint64) string {
			out, err := eng.ShowStep(fmt.Sprintf("%d", stepID), nil)
			if err != nil {
				return err.Error()
			}
			return out
		},
		OnUndo: func(stepID uint64) string {
			if err := eng.UndoWithOptions(fmt.Sprintf("%d", stepID), nil, nil, false); err != nil {
				return "Undo error: " + err.Error()
			}
			return fmt.Sprintf("Undid step #%d cleanly.", stepID)
		},
		OnPatchUndo: func(stepID uint64) string {
			if err := eng.UndoWithOptions(fmt.Sprintf("%d", stepID), nil, nil, true); err != nil {
				return "Patch undo error: " + err.Error()
			}
			return fmt.Sprintf("Interactive patch undo completed for step #%d.", stepID)
		},
		OnRewind: func(stepID uint64) string {
			if err := eng.Rewind(fmt.Sprintf("%d", stepID)); err != nil {
				return "Rewind error: " + err.Error()
			}
			return fmt.Sprintf("Rewound workspace to step #%d.", stepID)
		},
	})
}

func addTUICmds(root *cobra.Command) {
	tuiCmd := &cobra.Command{
		Use:   "tui",
		Short: "Launch interactive terminal browser for steps, diffs, and undo",
		RunE: func(cmd *cobra.Command, args []string) error {
			return runInteractiveTUI()
		},
	}

	completionCmd := &cobra.Command{
		Use:       "completion [bash|zsh|fish|powershell]",
		Short:     "Generate shell completion script",
		Args:      cobra.ExactArgs(1),
		ValidArgs: []string{"bash", "zsh", "fish", "powershell"},
		RunE: func(cmd *cobra.Command, args []string) error {
			switch args[0] {
			case "bash":
				return root.GenBashCompletion(os.Stdout)
			case "zsh":
				return root.GenZshCompletion(os.Stdout)
			case "fish":
				return root.GenFishCompletion(os.Stdout, true)
			case "powershell":
				return root.GenPowerShellCompletionWithDesc(os.Stdout)
			default:
				return fmt.Errorf("unsupported shell %q (use bash, zsh, fish, or powershell)", args[0])
			}
		},
	}

	root.AddCommand(tuiCmd, completionCmd)
}
