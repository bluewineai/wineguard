package main

import (
	"os"

	"wineguard/cli/internal/cli"
)

func main() {
	os.Exit(cli.Execute())
}
