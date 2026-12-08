package cli

import (
	"encoding/json"
	"fmt"
	"strconv"

	"github.com/spf13/cobra"

	"wineguard/cli/internal/state"
	"wineguard/cli/internal/ui"
)

func splitDashArgs(cmd *cobra.Command, args []string) (positional []string, pathspecs []string) {
	dash := cmd.ArgsLenAtDash()
	if dash < 0 {
		return args, nil
	}
	return args[:dash], args[dash:]
}

func addHistoryCmds(root *cobra.Command) {
	var oneline, interactive bool
	var limit int
	logCmd := &cobra.Command{
		Use:   "log [limit] [-i|--interactive] [-- <pathspec>...]",
		Short: "Show step journal history",
		RunE: func(cmd *cobra.Command, args []string) error {
			if interactive {
				return runInteractiveTUI()
			}
			pos, pathspecs := splitDashArgs(cmd, args)
			if len(pos) > 0 {
				if n, err := strconv.Atoi(pos[0]); err == nil && n > 0 {
					limit = n
				}
			}
			eng := state.NewEngine(repoRoot())
			if flagJSON {
				records, err := eng.ReadJournal()
				if err != nil {
					return err
				}
				if limit > 0 && len(records) > limit {
					records = records[len(records)-limit:]
				}
				b, _ := json.MarshalIndent(records, "", "  ")
				fmt.Println(string(b))
				return nil
			}
			if !oneline && len(pathspecs) == 0 {
				records, err := eng.ReadJournal()
				if err == nil && len(records) > 0 {
					if limit > 0 && len(records) > limit {
						records = records[len(records)-limit:]
					}
					var rows [][]string
					for i := len(records) - 1; i >= 0; i-- {
						r := records[i]
						ts := r.Timestamp
						if len(ts) >= 19 {
							ts = ts[11:19]
						}
						snap := string(r.SnapshotHash)
						if len(snap) > 8 {
							snap = snap[:8]
						}
						rows = append(rows, []string{
							fmt.Sprintf("%d", r.StepID),
							ui.Muted(ts),
							ui.Cyan(r.Branch),
							r.Agent,
							r.Tool,
							ui.Pill(string(r.Decision)),
							ui.Cyan(snap),
							r.Target,
						})
					}
					ui.PrintPaged(ui.RenderTable([]string{"STEP", "TIME", "BRANCH", "AGENT", "TOOL", "VERDICT", "SNAP", "TARGET"}, rows, map[int]bool{0: true}), flagNoPager)
					return nil
				}
			}
			out, err := eng.LogFiltered(limit, oneline, pathspecs)
			if err != nil {
				return err
			}
			ui.PrintPaged(out, flagNoPager)
			return nil
		},
	}
	logCmd.Flags().BoolVar(&oneline, "oneline", false, "Compact one-line-per-step format")
	logCmd.Flags().BoolVarP(&interactive, "interactive", "i", false, "Launch interactive TUI browser")
	logCmd.Flags().IntVarP(&limit, "max-count", "n", 25, "Maximum number of steps to display")

	showCmd := &cobra.Command{
		Use:   "show <rev> [-- <pathspec>...]",
		Short: "Show metadata and diff for a step revision (e.g. HEAD, HEAD~1, 4)",
		Args:  cobra.MinimumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			pos, pathspecs := splitDashArgs(cmd, args)
			if len(pos) == 0 {
				return fmt.Errorf("revision required")
			}
			out, err := state.NewEngine(repoRoot()).ShowStep(pos[0], pathspecs)
			if err != nil {
				return err
			}
			ui.PrintPaged(out, flagNoPager)
			return nil
		},
	}

	diffCmd := &cobra.Command{
		Use:   "diff [<rev>|<rev1>..<rev2>] [-- <pathspec>...]",
		Short: "Show unified file diff for a step or revision range",
		RunE: func(cmd *cobra.Command, args []string) error {
			pos, pathspecs := splitDashArgs(cmd, args)
			rev := "HEAD"
			if len(pos) > 0 {
				rev = pos[0]
			}
			out, err := state.NewEngine(repoRoot()).DiffRange(rev, pathspecs)
			if err != nil {
				return err
			}
			ui.PrintPaged(out, flagNoPager)
			return nil
		},
	}

	fsckCmd := &cobra.Command{
		Use:   "fsck",
		Short: "Verify cryptographic vault, hash chain, and object store integrity",
		RunE: func(cmd *cobra.Command, args []string) error {
			out, err := state.NewEngine(repoRoot()).Fsck()
			if err != nil {
				return err
			}
			fmt.Println(out)
			return nil
		},
	}

	root.AddCommand(logCmd, showCmd, diffCmd, fsckCmd)
}
