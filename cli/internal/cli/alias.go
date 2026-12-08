package cli

import (
	"fmt"
	"sort"
	"strings"

	"github.com/spf13/cobra"

	"wineguard/cli/internal/config"
)

func addAliasCmds(root *cobra.Command) {
	aliasCmd := &cobra.Command{
		Use:   "alias [name] [expansion]",
		Short: "List or define custom CLI command aliases in wineguard.yaml",
		Args:  cobra.MaximumNArgs(2),
		RunE: func(cmd *cobra.Command, args []string) error {
			rootDir := repoRoot()
			cfg, err := config.LoadPolicy(rootDir)
			if err != nil {
				return err
			}
			if len(args) == 0 {
				if len(cfg.Aliases) == 0 {
					fmt.Println("No aliases configured in wineguard.yaml.")
					return nil
				}
				var keys []string
				for k := range cfg.Aliases {
					keys = append(keys, k)
				}
				sort.Strings(keys)
				for _, k := range keys {
					fmt.Printf("%-12s -> %s\n", k, cfg.Aliases[k])
				}
				return nil
			}
			if len(args) == 1 {
				if val, ok := cfg.Aliases[args[0]]; ok {
					fmt.Printf("%s -> %s\n", args[0], val)
					return nil
				}
				return fmt.Errorf("alias %q not defined", args[0])
			}
			if cfg.Aliases == nil {
				cfg.Aliases = make(map[string]string)
			}
			cfg.Aliases[args[0]] = strings.TrimSpace(args[1])
			if err := config.SavePolicy(rootDir, cfg); err != nil {
				return err
			}
			fmt.Printf("Saved alias: %s -> %s\n", args[0], cfg.Aliases[args[0]])
			return nil
		},
	}

	root.AddCommand(aliasCmd)
}
