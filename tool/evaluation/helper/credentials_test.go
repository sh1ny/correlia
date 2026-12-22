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

func TestQueueSetupPreservesAValidPairAndRefusesInterruptedWrites(t *testing.T) {
	dir := t.TempDir()
	if err := writeInstall(dir, []byte("revision: 1\n"), false); err != nil {
		t.Fatal(err)
	}
	private := filepath.Join(dir, ".private")
	header := filepath.Join(private, queueHeader)
	digest := filepath.Join(private, queueDigest)
	if err := setupQueueOps(dir); err != nil {
		t.Fatal(err)
	}
	originalHeader, err := os.ReadFile(header)
	if err != nil {
		t.Fatal(err)
	}
	originalDigest, err := os.ReadFile(digest)
	if err != nil {
		t.Fatal(err)
	}
	if err := setupQueueOps(dir); err != nil {
		t.Fatal(err)
	}
	if bytes, _ := os.ReadFile(header); string(bytes) != string(originalHeader) {
		t.Fatal("setup rotated an existing operator token")
	}
	if bytes, _ := os.ReadFile(digest); string(bytes) != string(originalDigest) {
		t.Fatal("setup replaced an existing operator digest")
	}
	for name, broken := range map[string][]byte{
		queueHeader: nil,
		queueDigest: []byte(`{"evaluation-operator":"` + strings.Repeat("a", 64) + `"}`),
	} {
		path := filepath.Join(private, name)
		original, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, broken, 0600); err != nil {
			t.Fatal(err)
		}
		if err := setupQueueOps(dir); err == nil || !strings.Contains(err.Error(), "queue credentials") {
			t.Fatalf("setup accepted unfinished queue input %s", name)
		}
		if err := os.WriteFile(path, original, 0600); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.Remove(header); err != nil {
		t.Fatal(err)
	}
	if err := setupQueueOps(dir); err == nil || !strings.Contains(err.Error(), "queue credentials") {
		t.Fatal("setup failed to diagnose an incomplete queue credential pair")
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
	if err := writeInstall(dir, []byte("revision: 1\n"), false); err == nil ||
		!strings.Contains(err.Error(), "no data volumes") || !strings.Contains(err.Error(), ".setup-") {
		t.Fatal("setup did not distinguish an interrupted first run from lost credentials")
	}
	if content, _ := os.ReadFile(path); string(content) != "interrupted install" {
		t.Fatal("setup changed the interrupted inputs")
	}
	if _, err := os.Stat(filepath.Join(dir, ".private")); !os.IsNotExist(err) {
		t.Fatal("setup made new private files")
	}
}

// legacyPasswords is the private file shape shipped before sign-in existed.
func legacyPasswords(t *testing.T, dir string) (string, string) {
	t.Helper()
	path := filepath.Join(dir, ".private", passwordsName)
	database, err := os.ReadFile(filepath.Join(dir, ".private", dbPassword))
	if err != nil {
		t.Fatal(err)
	}
	legacy := "development:\n  database: \"" + strings.TrimSpace(string(database)) +
		"\"\n  serviceSecret: \"" + secret() + "\"\n"
	if err := os.WriteFile(path, []byte(legacy), 0600); err != nil {
		t.Fatal(err)
	}
	return path, legacy
}

func readSignInKeys(t *testing.T, path string) (string, string) {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	var configured passwords
	if !parseYAML(data, &configured, true) || configured.Development.EmailPepper == nil ||
		configured.Development.SessionPepper == nil {
		t.Fatal("setup did not write both sign-in values")
	}
	return *configured.Development.EmailPepper, *configured.Development.SessionPepper
}

func TestFreshSetupGeneratesDistinctSignInKeysOnce(t *testing.T) {
	dir := t.TempDir()
	if err := writeInstall(dir, []byte("revision: 1\n"), false); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(dir, ".private", passwordsName)
	email, session := readSignInKeys(t, path)
	if !validSecret(email) || !validSecret(session) || email == session {
		t.Fatal("the sign-in values are not two separate real secrets")
	}
	if err := writeInstall(dir, []byte("revision: 1\n"), true); err != nil {
		t.Fatal(err)
	}
	if e, s := readSignInKeys(t, path); e != email || s != session {
		t.Fatal("repeated setup replaced a sign-in value")
	}
}

func TestOnlySetupAddsThePairToACompleteOlderInstall(t *testing.T) {
	dir := t.TempDir()
	if err := writeInstall(dir, []byte("revision: 1\n"), false); err != nil {
		t.Fatal(err)
	}
	path, legacy := legacyPasswords(t, dir)
	if err := validateCredentials(dir); err == nil || !strings.Contains(err.Error(), "emailSecretHashPepper") ||
		!strings.Contains(err.Error(), "./setup") {
		t.Fatalf("startup did not send the installer to setup: %v", err)
	}
	if data, _ := os.ReadFile(path); string(data) != legacy {
		t.Fatal("startup validation changed the older file")
	}
	if err := writeInstall(dir, []byte("revision: 2\n"), true); err != nil {
		t.Fatal(err)
	}
	upgraded, _ := os.ReadFile(path)
	if !strings.HasPrefix(string(upgraded), legacy) {
		t.Fatal("setup changed an existing value")
	}
	if info, err := os.Stat(path); err != nil || info.Mode().Perm() != 0600 {
		t.Fatal("setup widened the private file mode")
	}
	if err := validateCredentials(dir); err != nil {
		t.Fatal(err)
	}
	if leftovers, _ := filepath.Glob(filepath.Join(dir, ".setup-*")); len(leftovers) != 0 {
		t.Fatal("setup left a staged copy of the private values")
	}
}

func TestIncompleteSignInKeysAreNeverRepaired(t *testing.T) {
	const email, session = "emailSecretHashPepper", "serverSideSessionKeyHashPepper"
	shared := secret()
	for name, tc := range map[string]struct {
		lines []string
		field string
	}{
		"only email":      {[]string{email, secret()}, session},
		"only session":    {[]string{session, secret()}, email},
		"empty email":     {[]string{email, "", session, secret()}, email},
		"malformed":       {[]string{email, secret(), session, "too-short-value"}, session},
		"the same values": {[]string{email, shared, session, shared}, session},
	} {
		t.Run(name, func(t *testing.T) {
			dir := t.TempDir()
			if err := writeInstall(dir, []byte("revision: 1\n"), false); err != nil {
				t.Fatal(err)
			}
			path, content := legacyPasswords(t, dir)
			for i := 0; i < len(tc.lines); i += 2 {
				content += "  " + tc.lines[i] + ": \"" + tc.lines[i+1] + "\"\n"
			}
			if err := os.WriteFile(path, []byte(content), 0600); err != nil {
				t.Fatal(err)
			}
			for stage, err := range map[string]error{
				"setup":   writeInstall(dir, []byte("revision: 1\n"), true),
				"startup": validateCredentials(dir),
			} {
				if err == nil || !strings.Contains(err.Error(), tc.field) {
					t.Fatalf("%s did not name %s: %v", stage, tc.field, err)
				}
				for i := 1; i < len(tc.lines); i += 2 {
					if tc.lines[i] != "" && strings.Contains(err.Error(), tc.lines[i]) {
						t.Fatalf("%s printed a private value", stage)
					}
				}
			}
			if data, _ := os.ReadFile(path); string(data) != content {
				t.Fatal("setup changed an incomplete file")
			}
		})
	}
}

func TestSetupLeavesAnOlderInstallAloneWhenAnotherFileIsBroken(t *testing.T) {
	dir := t.TempDir()
	if err := writeInstall(dir, []byte("revision: 1\n"), false); err != nil {
		t.Fatal(err)
	}
	path, legacy := legacyPasswords(t, dir)
	if err := os.Remove(filepath.Join(dir, ".private", keyName)); err != nil {
		t.Fatal(err)
	}
	if err := writeInstall(dir, []byte("revision: 1\n"), true); err == nil || !strings.Contains(err.Error(), keyName) {
		t.Fatalf("setup did not name the missing file: %v", err)
	}
	if data, _ := os.ReadFile(path); string(data) != legacy {
		t.Fatal("setup changed an incomplete older install")
	}
}
