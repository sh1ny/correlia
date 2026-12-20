package main

import (
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
)

func readInstall(t *testing.T, dir string) map[string]string {
	t.Helper()
	files := map[string]string{}
	for _, name := range []string{"ingest.yaml", ".private/" + passwordsName, ".private/" + dbPassword,
		".private/" + bearerName, ".private/" + secretsName, ".private/" + keyName} {
		data, err := os.ReadFile(filepath.Join(dir, name))
		if err != nil {
			t.Fatal(err)
		}
		files[name] = string(data)
	}
	return files
}

func inboxValue(t *testing.T, dir string) string {
	t.Helper()
	path := filepath.Join(dir, ".private", inboxName)
	info, err := os.Lstat(path)
	if err != nil {
		t.Fatalf("no inbox password: %v", err)
	}
	if info.Mode().Perm() != 0600 || !info.Mode().IsRegular() {
		t.Fatalf("inbox password mode %v", info.Mode())
	}
	data, _ := os.ReadFile(path)
	user, password, found := strings.Cut(strings.TrimSuffix(string(data), "\n"), ":")
	if !found || user != inboxUser || !validSecret(password) {
		t.Fatal("inbox password is not a real evaluation credential")
	}
	return string(data)
}

func TestNewInstallWritesTheInboxPassword(t *testing.T) {
	dir := t.TempDir()
	if err := writeInstall(dir, []byte("revision: 1\n"), false); err != nil {
		t.Fatal(err)
	}
	inboxValue(t, dir)
	if err := validateCredentials(dir); err != nil {
		t.Fatal(err)
	}
}

func TestSetupAddsOnlyAMissingInboxPassword(t *testing.T) {
	for _, data := range []bool{false, true} {
		dir := t.TempDir()
		if err := writeInstall(dir, []byte("revision: 1\n"), false); err != nil {
			t.Fatal(err)
		}
		before := readInstall(t, dir)
		first := inboxValue(t, dir)
		if err := writeInstall(dir, []byte("revision: 2\n"), data); err != nil {
			t.Fatal(err)
		}
		if inboxValue(t, dir) != first {
			t.Fatal("setup replaced an existing inbox password")
		}
		if err := os.Remove(filepath.Join(dir, ".private", inboxName)); err != nil {
			t.Fatal(err)
		}
		if err := writeInstall(dir, []byte("revision: 3\n"), data); err != nil {
			t.Fatalf("setup refused to add a missing inbox password: %v", err)
		}
		if inboxValue(t, dir) == first {
			t.Fatal("setup reused an earlier inbox password")
		}
		after := readInstall(t, dir)
		for name, content := range before {
			if after[name] != content {
				t.Fatalf("setup changed %s while adding the inbox password", name)
			}
		}
		entries, _ := os.ReadDir(filepath.Join(dir, ".private"))
		for _, entry := range entries {
			if strings.HasPrefix(entry.Name(), ".") {
				t.Fatalf("setup left scratch file %s", entry.Name())
			}
		}
	}
}

func TestStartRefusesAMissingOrUnreadableInboxPasswordNamingSetup(t *testing.T) {
	dir := t.TempDir()
	if err := writeInstall(dir, []byte("revision: 1\n"), false); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(dir, ".private", inboxName)
	value := inboxValue(t, dir)
	check := func(name string) {
		t.Helper()
		err := validateCredentials(dir)
		if err == nil || !strings.Contains(err.Error(), inboxName) || !strings.Contains(err.Error(), "./setup") {
			t.Fatalf("%s: start did not name the inbox password and setup: %v", name, err)
		}
		if strings.Contains(err.Error(), strings.TrimSpace(value)) {
			t.Fatalf("%s: the refusal shows the password", name)
		}
	}
	if err := os.Chmod(path, 0); err != nil {
		t.Fatal(err)
	}
	check("unreadable")
	if err := os.Chmod(path, 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte("evaluation:sample\n"), 0600); err != nil {
		t.Fatal(err)
	}
	check("sample")
	if err := os.Remove(path); err != nil {
		t.Fatal(err)
	}
	check("missing")
}

func TestSetupWritesNoInboxPasswordWhileAnotherCredentialIsMissing(t *testing.T) {
	dir := t.TempDir()
	if err := writeInstall(dir, []byte("revision: 1\n"), false); err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{inboxName, dbPassword} {
		if err := os.Remove(filepath.Join(dir, ".private", name)); err != nil {
			t.Fatal(err)
		}
	}
	err := writeInstall(dir, []byte("revision: 2\n"), true)
	if err == nil || !strings.Contains(err.Error(), dbPassword) {
		t.Fatalf("setup did not name the database password file: %v", err)
	}
	if _, err := os.Lstat(filepath.Join(dir, ".private", inboxName)); !os.IsNotExist(err) {
		t.Fatal("setup wrote an inbox password beside a missing credential")
	}
}

func TestConcurrentSetupsWriteOneInboxPassword(t *testing.T) {
	dir := t.TempDir()
	if err := writeInstall(dir, []byte("revision: 1\n"), false); err != nil {
		t.Fatal(err)
	}
	if err := os.Remove(filepath.Join(dir, ".private", inboxName)); err != nil {
		t.Fatal(err)
	}
	var wg sync.WaitGroup
	errs := make(chan error, 8)
	for range 8 {
		wg.Go(func() { errs <- writeInstall(dir, []byte("revision: 1\n"), true) })
	}
	wg.Wait()
	close(errs)
	for err := range errs {
		if err != nil {
			t.Fatal(err)
		}
	}
	inboxValue(t, dir)
}
