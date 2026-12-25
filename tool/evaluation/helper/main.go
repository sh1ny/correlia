// Creates or checks the JetStream stream of the Compose installation.
package main

import (
	"fmt"
	"os"
)

func main() {
	if len(os.Args) != 2 || os.Args[1] != "stream-init" {
		fmt.Fprintln(os.Stderr, "Usage: evaluation stream-init")
		os.Exit(2)
	}
	if err := setupStream(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
