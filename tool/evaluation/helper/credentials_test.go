package main

import (
	"encoding/base64"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestPrivateFilesRejectUnsafeInputsAndKeepInstalledBytes(t *testing.T) {
	dir := t.TempDir()
	if err := writeInstall(dir, []byte("revision: 1\n"), false); err != nil {
		t.Fatal(err)
	}
	if err := validateCredentials(dir); err != nil {
		t.Fatal(err)
	}
	password := filepath.Join(dir, ".private", "postgres.password")
	original, err := os.ReadFile(password)
	if err != nil {
		t.Fatal(err)
	}
	if err := writeInstall(dir, []byte("revision: 2\n"), false); err != nil {
		t.Fatal(err)
	}
	if actual, _ := os.ReadFile(password); string(actual) != string(original) {
		t.Fatal("repeated setup replaced the installed password")
	}
	cases := map[string]string{
		"malformed": "not formatted",
		"sample":    base64.RawURLEncoding.EncodeToString(make([]byte, 32)),
		"mismatch":  base64.RawURLEncoding.EncodeToString([]byte("0123456789abcdefghijkABCDEFGHIJK")),
	}
	for name, value := range cases {
		t.Run(name, func(t *testing.T) {
			if err := os.WriteFile(password, []byte(value), 0600); err != nil {
				t.Fatal(err)
			}
			err := validateCredentials(dir)
			if err == nil || !strings.Contains(err.Error(), "postgres.password") || strings.Contains(err.Error(), value) {
				t.Fatal("preflight did not report a safe database password error")
			}
		})
	}
}

func TestPreflightRefusesMalformedAdditionalSecret(t *testing.T) {
	dir := t.TempDir()
	if err := writeInstall(dir, []byte("revision: 1\n"), false); err != nil {
		t.Fatal(err)
	}
	private := filepath.Join(dir, ".private")
	bearer, err := os.ReadFile(filepath.Join(private, bearerName))
	if err != nil {
		t.Fatal(err)
	}
	data := `{"` + secretRef + `":"` + strings.TrimSpace(string(bearer)) + `","extra":{"bytes":"not standard base64!"}}`
	if err := os.WriteFile(filepath.Join(private, secretsName), []byte(data), 0600); err != nil {
		t.Fatal(err)
	}
	if err := validateCredentials(dir); err == nil || !strings.Contains(err.Error(), secretsName) {
		t.Fatal("preflight admitted malformed imported bytes")
	}
}

func TestExistingVolumeOrInterruptedInstallNeverCreatesNewCredentials(t *testing.T) {
	dir := t.TempDir()
	if err := writeInstall(dir, []byte("revision: 1\n"), true); err == nil {
		t.Fatal("setup accepted existing data without private files")
	}
	path := filepath.Join(dir, "ingest.yaml")
	if err := os.WriteFile(path, []byte("interrupted install"), 0644); err != nil {
		t.Fatal(err)
	}
	if err := writeInstall(dir, []byte("revision: 1\n"), false); err == nil {
		t.Fatal("setup accepted a partial installation")
	}
	if content, _ := os.ReadFile(path); string(content) != "interrupted install" {
		t.Fatal("setup changed the interrupted inputs")
	}
	if _, err := os.Stat(filepath.Join(dir, ".private")); !os.IsNotExist(err) {
		t.Fatal("setup made new private files")
	}
}
