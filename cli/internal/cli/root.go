package cli

import (
	"fmt"
	"os"
	"strings"

	"github.com/spf13/cobra"

	"wineguard/cli/internal/config"
	"wineguard/cli/internal/telemetry"
)

var (
	flagJSON    bool
	flagQuiet   bool
	flagVerbose bool
	flagNoColor bool
	flagNoPager bool
	flagRepo    string
)

func repoRoot() string {
	if flagRepo != "" {
		return flagRepo
	}
	wd, err := os.Getwd()
	if err != nil {
		return "."
	}
	return wd
}

func NewRootCmd() *cobra.Command {
	root := &cobra.Command{
		Use:     "wineguard",
		Short:   "Policy guardrails and shadow-Git recovery for coding agents",
		Version: telemetry.CLIVersion,
		SilenceUsage:  true,
		SilenceErrors: true,
		PersistentPreRun: func(cmd *cobra.Command, args []string) {
			if flagNoColor {
				_ = os.Setenv("NO_COLOR", "1")
			}
			config.LoadDotEnv(repoRoot())
		},
	}

	root.PersistentFlags().BoolVar(&flagJSON, "json", false, "Output machine-readable JSON")
	root.PersistentFlags().BoolVarP(&flagQuiet, "quiet", "q", false, "Suppress non-essential output")
	root.PersistentFlags().BoolVarP(&flagVerbose, "verbose", "v", false, "Enable verbose output")
	root.PersistentFlags().BoolVar(&flagNoColor, "no-color", false, "Disable ANSI color output")
	root.PersistentFlags().BoolVar(&flagNoPager, "no-pager", false, "Do not pipe output into $PAGER")
	root.PersistentFlags().StringVar(&flagRepo, "repo", "", "Override repository root path")

	addHistoryCmds(root)
	addRecoveryCmds(root)
	addBisectCmds(root)
	addSearchCmds(root)
	addAliasCmds(root)
	addTUICmds(root)
	addDoctorCmds(root)
	addRuntimeCmds(root)

	return root
}

func expandAliases(root *cobra.Command) {
	if len(os.Args) < 2 {
		return
	}
	sub := os.Args[1]
	if strings.HasPrefix(sub, "-") {
		return
	}
	for _, c := range root.Commands() {
		if c.Name() == sub || c.HasAlias(sub) {
			return
		}
	}
	cfg, err := config.LoadPolicy(repoRoot())
	if err != nil || cfg == nil || len(cfg.Aliases) == 0 {
		return
	}
	if expansion, ok := cfg.Aliases[sub]; ok && strings.TrimSpace(expansion) != "" {
		parts := strings.Fields(expansion)
		os.Args = append(append([]string{os.Args[0]}, parts...), os.Args[2:]...)
	}
}

func Execute() int {
	defer telemetry.RecoverAndReport("cli")
	root := NewRootCmd()
	expandAliases(root)
	if err := root.Execute(); err != nil {
		if !flagQuiet {
			msg := err.Error()
			if strings.Contains(msg, "unknown command") && len(os.Args) > 1 {
				if suggestion := suggestCommand(root, os.Args[1]); suggestion != "" {
					fmt.Fprintf(os.Stderr, "wineguard: '%s' is not a wineguard command. Did you mean '%s'?\n", os.Args[1], suggestion)
					return 1
				}
			}
			fmt.Fprintln(os.Stderr, err)
		}
		if exitErr, ok := err.(exitCodeError); ok {
			return exitErr.code
		}
		return 1
	}
	return 0
}

func suggestCommand(root *cobra.Command, input string) string {
	best := ""
	bestDist := 3
	for _, c := range root.Commands() {
		d := levenshtein(strings.ToLower(input), strings.ToLower(c.Name()))
		if d < bestDist {
			bestDist = d
			best = c.Name()
		}
	}
	return best
}

func levenshtein(a, b string) int {
	dp := make([][]int, len(a)+1)
	for i := range dp {
		dp[i] = make([]int, len(b)+1)
		dp[i][0] = i
	}
	for j := range dp[0] {
		dp[0][j] = j
	}
	for i := 1; i <= len(a); i++ {
		for j := 1; j <= len(b); j++ {
			cost := 1
			if a[i-1] == b[j-1] {
				cost = 0
			}
			m := dp[i-1][j] + 1
			if dp[i][j-1]+1 < m {
				m = dp[i][j-1] + 1
			}
			if dp[i-1][j-1]+cost < m {
				m = dp[i-1][j-1] + cost
			}
			dp[i][j] = m
		}
	}
	return dp[len(a)][len(b)]
}

type exitCodeError struct {
	code int
	msg  string
}

func (e exitCodeError) Error() string { return e.msg }
