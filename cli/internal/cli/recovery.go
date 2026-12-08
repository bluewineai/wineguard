package cli

import (
	"fmt"
	"strconv"
	"strings"

	"github.com/spf13/cobra"

	"wineguard/cli/internal/daemon"
	"wineguard/cli/internal/state"
	"wineguard/cli/internal/telemetry"
	"wineguard/cli/internal/ui"
	"wineguard/cli/pkg/types"
)

func addRecoveryCmds(root *cobra.Command) {
	var undoSkipFiles []string
	var undoPatch, undoAbort, undoContinue bool
	undoCmd := &cobra.Command{
		Use:   "undo <rev> [-p|--patch] [--abort|--continue] [--skip-files a,b] [-- <pathspec>...]",
		Short: "Surgically revert only the changes introduced at <rev> via 3-way merge",
		Args:  cobra.ArbitraryArgs,
		RunE: func(cmd *cobra.Command, args []string) error {
			rootDir := repoRoot()
			eng := state.NewEngine(rootDir)
			if undoAbort {
				if err := eng.AbortConflict("undo"); err != nil {
					return err
				}
				fmt.Println("Aborted undo and restored pre-undo workspace.")
				return nil
			}
			if undoContinue {
				if err := eng.ContinueConflict("undo"); err != nil {
					return err
				}
				fmt.Println("Completed undo after conflict resolution.")
				return nil
			}
			pos, pathspecs := splitDashArgs(cmd, args)
			if len(pos) == 0 {
				return fmt.Errorf("revision required")
			}
			if err := eng.UndoWithOptions(pos[0], undoSkipFiles, pathspecs, undoPatch); err != nil {
				return err
			}
			if latest, err := eng.LatestStep(); err == nil && latest != nil {
				daemon.EmitStepAsync(rootDir, *latest)
			}
			fmt.Printf("Undid %s cleanly.\n", pos[0])
			return nil
		},
	}
	undoCmd.Flags().StringSliceVar(&undoSkipFiles, "skip-files", nil, "Files or globs to exclude from undo")
	undoCmd.Flags().BoolVarP(&undoPatch, "patch", "p", false, "Interactively select file hunks to undo")
	undoCmd.Flags().BoolVar(&undoAbort, "abort", false, "Abort an in-progress conflicted undo")
	undoCmd.Flags().BoolVar(&undoContinue, "continue", false, "Finalize an undo after resolving conflicts")

	var includeSelf bool
	var rewindPatch bool
	var skipSteps []string
	var rewindSkipFiles []string
	rewindCmd := &cobra.Command{
		Use:   "rewind <rev> [--include-self] [-p|--patch] [--skip 4,7] [--skip-files a,b]",
		Short: "Restore workspace files and SQL rows to <rev>",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			opts := state.RewindOptions{
				IncludeSelf: includeSelf,
				Patch:       rewindPatch,
				SkipSteps:   make(map[types.StepID]bool),
				SkipFiles:   rewindSkipFiles,
			}
			for _, part := range skipSteps {
				for _, s := range strings.Split(part, ",") {
					if id, err := strconv.ParseUint(strings.TrimSpace(s), 10, 64); err == nil {
						opts.SkipSteps[types.StepID(id)] = true
					}
				}
			}
			rootDir := repoRoot()
			eng := state.NewEngine(rootDir)
			if err := eng.RewindWithOptions(args[0], opts); err != nil {
				return err
			}
			if latest, err := eng.LatestStep(); err == nil && latest != nil {
				daemon.EmitStepAsync(rootDir, *latest)
			}
			telemetry.Info("cli", "Rewound workspace", map[string]interface{}{"target": args[0]})
			fmt.Println("Rewound workspace to:", args[0])
			return nil
		},
	}
	rewindCmd.Flags().BoolVar(&includeSelf, "include-self", false, "Also revert the target step's own changes")
	rewindCmd.Flags().BoolVarP(&rewindPatch, "patch", "p", false, "Interactively select file changes to rewind")
	rewindCmd.Flags().StringSliceVar(&skipSteps, "skip", nil, "Step IDs to preserve on top of rewound state")
	rewindCmd.Flags().StringSliceVar(&rewindSkipFiles, "skip-files", nil, "Files or globs to exclude from rewind")

	reflogCmd := &cobra.Command{
		Use:   "reflog",
		Short: "Show history of HEAD movements (rewind, undo, fork, checkout, merge)",
		RunE: func(cmd *cobra.Command, args []string) error {
			out, err := state.NewEngine(repoRoot()).Reflog()
			if err != nil {
				return err
			}
			ui.PrintPaged(out, flagNoPager)
			return nil
		},
	}

	var forkFrom string
	forkCmd := &cobra.Command{
		Use:   "fork <branch>",
		Short: "Create a counterfactual shadow branch",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := state.NewEngine(repoRoot()).Fork(args[0], forkFrom); err != nil {
				return err
			}
			fmt.Println("Forked and switched to shadow branch:", args[0])
			return nil
		},
	}
	forkCmd.Flags().StringVar(&forkFrom, "from", "", "Starting revision (step ID, branch, or hash)")

	checkoutCmd := &cobra.Command{
		Use:   "checkout <branch>",
		Short: "Switch active shadow branch",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := state.NewEngine(repoRoot()).Checkout(args[0]); err != nil {
				return err
			}
			fmt.Println("Switched to shadow branch:", args[0])
			return nil
		},
	}

	var brList, brDel, brRename bool
	branchCmd := &cobra.Command{
		Use:   "branch [name] [new-name]",
		Short: "List, delete (-d), or rename (-m) shadow branches",
		RunE: func(cmd *cobra.Command, args []string) error {
			eng := state.NewEngine(repoRoot())
			switch {
			case brDel:
				if len(args) < 1 {
					return fmt.Errorf("branch name required")
				}
				return eng.BranchDelete(args[0])
			case brRename:
				if len(args) < 2 {
					return fmt.Errorf("old and new branch names required")
				}
				return eng.BranchRename(args[0], args[1])
			case brList || len(args) == 0:
				out, err := eng.BranchList()
				if err != nil {
					return err
				}
				fmt.Println(out)
				return nil
			default:
				return eng.Fork(args[0], "")
			}
		},
	}
	branchCmd.Flags().BoolVarP(&brList, "list", "l", false, "List shadow branches")
	branchCmd.Flags().BoolVarP(&brDel, "delete", "d", false, "Delete a shadow branch")
	branchCmd.Flags().BoolVarP(&brRename, "move", "m", false, "Rename a shadow branch")

	var mergeAbort, mergeContinue bool
	mergeCmd := &cobra.Command{
		Use:     "merge <branch> [--abort|--continue]",
		Aliases: []string{"merge-branch"},
		Short:   "Merge a counterfactual shadow branch into the active branch",
		Args:    cobra.MaximumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			eng := state.NewEngine(repoRoot())
			if mergeAbort {
				if err := eng.AbortConflict("merge"); err != nil {
					return err
				}
				fmt.Println("Aborted merge and restored pre-merge workspace.")
				return nil
			}
			if mergeContinue {
				if err := eng.ContinueConflict("merge"); err != nil {
					return err
				}
				fmt.Println("Completed merge after conflict resolution.")
				return nil
			}
			if len(args) == 0 {
				return fmt.Errorf("branch name required")
			}
			if err := eng.MergeBranch(args[0]); err != nil {
				return err
			}
			fmt.Println("Merged shadow branch:", args[0])
			return nil
		},
	}
	mergeCmd.Flags().BoolVar(&mergeAbort, "abort", false, "Abort an in-progress conflicted merge")
	mergeCmd.Flags().BoolVar(&mergeContinue, "continue", false, "Finalize a merge after resolving conflicts")

	var resolveOurs, resolveTheirs bool
	resolveCmd := &cobra.Command{
		Use:   "resolve <file> (--ours | --theirs)",
		Short: "Resolve a conflicted text or binary file using ours or theirs",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			if resolveOurs == resolveTheirs {
				return fmt.Errorf("specify exactly one of --ours or --theirs")
			}
			side := "ours"
			if resolveTheirs {
				side = "theirs"
			}
			if err := state.NewEngine(repoRoot()).ResolveConflict(args[0], side); err != nil {
				return err
			}
			fmt.Printf("Resolved %s using --%s.\n", args[0], side)
			return nil
		},
	}
	resolveCmd.Flags().BoolVar(&resolveOurs, "ours", false, "Keep the current workspace version")
	resolveCmd.Flags().BoolVar(&resolveTheirs, "theirs", false, "Accept the incoming/target version")

	var stashMsg string
	stashCmd := &cobra.Command{
		Use:   "stash [push|pop|list|drop]",
		Short: "Stash or restore uncommitted workspace changes",
		Args:  cobra.MaximumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			action := "push"
			if len(args) > 0 {
				action = args[0]
			}
			out, err := state.NewEngine(repoRoot()).Stash(action, stashMsg)
			if err != nil {
				return err
			}
			fmt.Println(out)
			return nil
		},
	}
	stashCmd.Flags().StringVarP(&stashMsg, "message", "m", "", "Optional stash message")

	var tagDelete bool
	tagCmd := &cobra.Command{
		Use:   "tag [name|list] [rev]",
		Short: "Create, list, or delete named step tags",
		Args:  cobra.MaximumNArgs(2),
		RunE: func(cmd *cobra.Command, args []string) error {
			eng := state.NewEngine(repoRoot())
			if tagDelete {
				if len(args) == 0 {
					return fmt.Errorf("tag name required for -d")
				}
				return eng.TagDelete(args[0])
			}
			if len(args) == 0 || (len(args) == 1 && args[0] == "list") {
				out, err := eng.TagList()
				if err != nil {
					return err
				}
				if out != "" {
					fmt.Println(out)
				}
				return nil
			}
			rev := ""
			if len(args) > 1 {
				rev = args[1]
			}
			return eng.Tag(args[0], rev)
		},
	}
	tagCmd.Flags().BoolVarP(&tagDelete, "delete", "d", false, "Delete a named tag")

	var cpAbort, cpContinue bool
	cherryPickCmd := &cobra.Command{
		Use:   "cherry-pick <rev> [--abort|--continue]",
		Short: "Apply a single step's changes onto the current branch via 3-way merge",
		Args:  cobra.MaximumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			eng := state.NewEngine(repoRoot())
			if cpAbort {
				if err := eng.AbortConflict("cherry-pick"); err != nil {
					return err
				}
				fmt.Println("Aborted cherry-pick and restored workspace.")
				return nil
			}
			if cpContinue {
				if err := eng.ContinueConflict("cherry-pick"); err != nil {
					return err
				}
				fmt.Println("Completed cherry-pick after conflict resolution.")
				return nil
			}
			if len(args) == 0 {
				return fmt.Errorf("revision required")
			}
			if err := eng.CherryPick(args[0]); err != nil {
				return err
			}
			fmt.Println("Cherry-picked step:", args[0])
			return nil
		},
	}
	cherryPickCmd.Flags().BoolVar(&cpAbort, "abort", false, "Abort an in-progress conflicted cherry-pick")
	cherryPickCmd.Flags().BoolVar(&cpContinue, "continue", false, "Finalize a cherry-pick after resolving conflicts")

	root.AddCommand(undoCmd, rewindCmd, reflogCmd, forkCmd, checkoutCmd, branchCmd, mergeCmd, cherryPickCmd, resolveCmd, stashCmd, tagCmd)
}
