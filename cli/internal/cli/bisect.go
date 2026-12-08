package cli

import (
	"fmt"

	"github.com/spf13/cobra"

	"wineguard/cli/internal/state"
)

func addBisectCmds(root *cobra.Command) {
	bisectCmd := &cobra.Command{
		Use:   "bisect <start|good|bad|run|reset>",
		Short: "Binary search across recorded steps to find which step broke a test or build",
	}

	startCmd := &cobra.Command{
		Use:   "start",
		Short: "Initialize a bisect session",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := state.NewEngine(repoRoot()).BisectStart(); err != nil {
				return err
			}
			fmt.Println("Bisect session started. Mark `good <rev>` and `bad [rev]`.")
			return nil
		},
	}

	goodCmd := &cobra.Command{
		Use:   "good [rev]",
		Short: "Mark a step as good (passing)",
		Args:  cobra.MaximumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			rev := "HEAD"
			if len(args) > 0 {
				rev = args[0]
			}
			msg, err := state.NewEngine(repoRoot()).BisectMark("good", rev)
			if err != nil {
				return err
			}
			fmt.Println(msg)
			return nil
		},
	}

	badCmd := &cobra.Command{
		Use:   "bad [rev]",
		Short: "Mark a step as bad (failing)",
		Args:  cobra.MaximumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			rev := "HEAD"
			if len(args) > 0 {
				rev = args[0]
			}
			msg, err := state.NewEngine(repoRoot()).BisectMark("bad", rev)
			if err != nil {
				return err
			}
			fmt.Println(msg)
			return nil
		},
	}

	runCmd := &cobra.Command{
		Use:   "run <command> [args...]",
		Short: "Automatically run a test command across bisect midpoints",
		Args:  cobra.MinimumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			msg, err := state.NewEngine(repoRoot()).BisectRun(args)
			if err != nil {
				return err
			}
			fmt.Println(msg)
			return nil
		},
	}

	resetCmd := &cobra.Command{
		Use:   "reset",
		Short: "End bisect and restore the original workspace state",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := state.NewEngine(repoRoot()).BisectReset(); err != nil {
				return err
			}
			fmt.Println("Bisect reset; restored original workspace.")
			return nil
		},
	}

	bisectCmd.AddCommand(startCmd, goodCmd, badCmd, runCmd, resetCmd)
	root.AddCommand(bisectCmd)
}
