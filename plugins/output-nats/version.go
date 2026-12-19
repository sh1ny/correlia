package main

import (
	_ "embed"
	"strings"
)

// VERSION also supplies the private layout install. Embedding it keeps plain
// go build and release builds in agreement without injected linker flags.
//
//go:embed VERSION
var embeddedVersion string

var version = strings.TrimSpace(embeddedVersion)
