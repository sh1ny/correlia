package main

import (
	"crypto/sha256"
	"fmt"
	"io"
	"os"
)

const pluginPath = "/opt/correlia/plugins/output-nats"

func pluginDigest() (string, error) {
	file, err := os.Open(pluginPath)
	if err != nil {
		return "", err
	}
	defer file.Close()
	hash := sha256.New()
	if _, err := io.Copy(hash, file); err != nil {
		return "", err
	}
	return fmt.Sprintf("%x", hash.Sum(nil)), nil
}

func main() {
	if len(os.Args) != 2 || os.Args[1] != "plugin-digest" {
		fmt.Fprintln(os.Stderr, "expected an evaluation command")
		os.Exit(2)
	}
	digest, err := pluginDigest()
	if err != nil {
		fmt.Fprintln(os.Stderr, "could not read the bundled output-nats executable")
		os.Exit(1)
	}
	fmt.Println(digest)
}
