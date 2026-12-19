package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	pluginv1 "github.com/sh1ny/correlia/plugins/protocol/correlia/plugin/v1"
)

func TestMetadataUsesBuildVersion(t *testing.T) {
	const version = "9.9.9"
	if os.Getenv("CORRELIA_TEST_VERSION_COPY") == "1" {
		metadata, err := (&outputServices{}).GetMetadata(t.Context(), &pluginv1.GetMetadataRequest{})
		if err != nil || metadata.GetVersion() != version {
			t.Fatalf("metadata version = %q, err = %v", metadata.GetVersion(), err)
		}
		return
	}
	dir := t.TempDir()
	files, err := filepath.Glob("*.go")
	if err != nil {
		t.Fatal(err)
	}
	args := []string{"test", "-mod=readonly", "-run", "^TestMetadataUsesBuildVersion$"}
	for _, name := range files {
		if strings.HasSuffix(name, "_test.go") && name != "version_test.go" {
			continue
		}
		file, err := os.ReadFile(name)
		if err != nil {
			t.Fatal(err)
		}
		target := filepath.Join(dir, name)
		if err := os.WriteFile(target, file, 0600); err != nil {
			t.Fatal(err)
		}
		args = append(args, target)
	}
	if err := os.WriteFile(filepath.Join(dir, "VERSION"), []byte(version+"\n"), 0600); err != nil {
		t.Fatal(err)
	}
	cmd := exec.CommandContext(t.Context(), "go", args...)
	cmd.Env = append(os.Environ(), "CORRELIA_TEST_VERSION_COPY=1")
	if output, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("version build: %v\n%s", err, output)
	}
}
