package main

import (
	"os"

	"github.com/brunoamaral507/file-browser-sync/server/cmd"
)

func main() {
	if err := cmd.Execute(); err != nil {
		os.Exit(1)
	}
}
