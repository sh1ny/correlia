// Creates or checks the JetStream stream of an installation.
package main

import (
	"fmt"
	"os"
	"slices"
)

func main() {
	url := "nats://nats:4222"
	switch args := os.Args[1:]; {
	case slices.Equal(args, []string{"stream-init"}):
	case slices.Equal(args, []string{"stream-init", "--local"}):
		url = "nats://127.0.0.1:4222"
	default:
		fmt.Fprintln(os.Stderr, "Usage: evaluation stream-init [--local]")
		os.Exit(2)
	}
	if err := setupStream(url); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
