package cli

import (
	"encoding/json"
	"fmt"

	"github.com/spf13/cobra"

	"wineguard/cli/internal/state"
	"wineguard/cli/internal/ui"
)

func addSearchCmds(root *cobra.Command) {
	var diffMode bool
	var jsonOut bool
	var limit int
	searchCmd := &cobra.Command{
		Use:   "search <query> [--diff] [--limit N] [--json]",
		Short: "Search step targets, SQL history, and diff contents",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			matches, err := state.NewEngine(repoRoot()).SearchJournal(args[0], diffMode, limit)
			if err != nil {
				return err
			}
			if jsonOut {
				raw, _ := json.MarshalIndent(matches, "", "  ")
				fmt.Println(string(raw))
				return nil
			}
			if len(matches) == 0 {
				fmt.Println("No matching steps found.")
				return nil
			}
			var out string
			for _, m := range matches {
				out += fmt.Sprintf("%s  %-14s  %s\n", ui.Bold(fmt.Sprintf("#%d", m.StepID)), m.Tool, m.Excerpt)
			}
			ui.PrintPaged(out, flagNoPager)
			return nil
		},
	}
	searchCmd.Flags().BoolVarP(&diffMode, "diff", "S", false, "Search added/removed diff lines across steps")
	searchCmd.Flags().BoolVar(&jsonOut, "json", false, "Output JSON")
	searchCmd.Flags().IntVar(&limit, "limit", 50, "Maximum matches to return")

	var dryRun, force bool
	var sinceRev string
	cleanCmd := &cobra.Command{
		Use:   "clean [-n|--dry-run] [-f|--force] [--since <rev>]",
		Short: "Remove untracked workspace files created since <rev>",
		RunE: func(cmd *cobra.Command, args []string) error {
			if !dryRun && !force {
				return fmt.Errorf("refusing to delete untracked files without -f/--force (use -n/--dry-run to preview)")
			}
			files, err := state.NewEngine(repoRoot()).CleanUntracked(sinceRev, force && !dryRun)
			if err != nil {
				return err
			}
			if len(files) == 0 {
				fmt.Println("No untracked files to clean.")
				return nil
			}
			prefix := "Would remove"
			if force && !dryRun {
				prefix = "Removed"
			}
			for _, f := range files {
				fmt.Printf("%s %s\n", prefix, f)
			}
			return nil
		},
	}
	cleanCmd.Flags().BoolVarP(&dryRun, "dry-run", "n", false, "Preview files that would be removed")
	cleanCmd.Flags().BoolVarP(&force, "force", "f", false, "Actually remove untracked files")
	cleanCmd.Flags().StringVar(&sinceRev, "since", "HEAD", "Reference revision to compare against")

	root.AddCommand(searchCmd, cleanCmd)
}
