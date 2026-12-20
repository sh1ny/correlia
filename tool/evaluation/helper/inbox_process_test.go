package main

import (
	"bufio"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"
)

// The kill tests run real setup processes: this test binary again, running
// TestSetupProcess, which stops at the step named by inboxStopEnv until its
// standard input gets a line.
const (
	inboxRootEnv = "CORRELIA_INBOX_TEST_ROOT"
	inboxStopEnv = "CORRELIA_INBOX_TEST_STOP"
)

// TestSetupProcess is the child side: one setup run on an existing install.
func TestSetupProcess(t *testing.T) {
	root := os.Getenv(inboxRootEnv)
	if root == "" {
		t.Skip("runs only as a child of the setup process tests")
	}
	stop := os.Getenv(inboxStopEnv)
	input := bufio.NewReader(os.Stdin)
	inboxStep = func(step string) {
		fmt.Println(step)
		if step == stop {
			if _, err := input.ReadString('\n'); err != nil {
				os.Exit(3)
			}
		}
	}
	if err := writeInstall(root, []byte("revision: 1\n"), true); err != nil {
		fmt.Println("error:", err)
		os.Exit(1)
	}
	fmt.Println("done")
}

type setupProcess struct {
	cmd   *exec.Cmd
	stop  string
	stdin io.WriteCloser
	lines chan string
	seen  []string
}

// startSetup starts one setup process on dir that stops at stop ("" for
// none).
func startSetup(t *testing.T, dir, stop string) *setupProcess {
	t.Helper()
	cmd := exec.Command(os.Args[0], "-test.run=^TestSetupProcess$")
	cmd.Env = append(os.Environ(), inboxRootEnv+"="+dir, inboxStopEnv+"="+stop)
	stdin, err := cmd.StdinPipe()
	if err != nil {
		t.Fatal(err)
	}
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	process := &setupProcess{cmd: cmd, stop: stop, stdin: stdin, lines: make(chan string, 16)}
	go func() {
		scanner := bufio.NewScanner(stdout)
		for scanner.Scan() {
			process.lines <- scanner.Text()
		}
		close(process.lines)
	}()
	t.Cleanup(func() {
		_ = cmd.Process.Kill()
		_ = cmd.Wait()
	})
	return process
}

// reach waits until the process prints step.
func (p *setupProcess) reach(t *testing.T, step string) {
	t.Helper()
	timeout := time.After(time.Minute)
	for {
		select {
		case line, open := <-p.lines:
			if !open {
				t.Fatalf("setup ended before %q; it printed %v", step, p.seen)
			}
			p.seen = append(p.seen, line)
			if line == step {
				return
			}
		case <-timeout:
			t.Fatalf("setup never reached %q; it printed %v", step, p.seen)
		}
	}
}

// finish lets a process that stops go on and returns everything it printed.
func (p *setupProcess) finish(t *testing.T) []string {
	t.Helper()
	if p.stop != "" {
		if _, err := io.WriteString(p.stdin, "\n"); err != nil {
			t.Fatal(err)
		}
	}
	for line := range p.lines {
		p.seen = append(p.seen, line)
	}
	if err := p.cmd.Wait(); err != nil {
		t.Fatalf("setup failed: %v; it printed %v", err, p.seen)
	}
	return p.seen
}

func installWithoutInbox(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	if err := writeInstall(dir, []byte("revision: 1\n"), false); err != nil {
		t.Fatal(err)
	}
	if err := os.Remove(filepath.Join(dir, ".private", inboxName)); err != nil {
		t.Fatal(err)
	}
	return dir
}

func TestKilledSetupLeavesNoInboxPasswordOrAWholeOne(t *testing.T) {
	for _, stop := range []string{"staged", "published"} {
		t.Run("killed after "+stop, func(t *testing.T) {
			dir := installWithoutInbox(t)
			before := readInstall(t, dir)
			process := startSetup(t, dir, stop)
			process.reach(t, stop)
			if err := process.cmd.Process.Kill(); err != nil {
				t.Fatal(err)
			}
			_ = process.cmd.Wait()

			path := filepath.Join(dir, ".private", inboxName)
			first := ""
			switch stop {
			case "staged":
				if _, err := os.Lstat(path); !os.IsNotExist(err) {
					t.Fatalf("a setup killed before its rename left an inbox password: %v", err)
				}
			case "published":
				first = inboxValue(t, dir)
			}

			// The next setup recovers: it adds a whole password where none
			// was published and keeps the one that was.
			if err := writeInstall(dir, []byte("revision: 1\n"), true); err != nil {
				t.Fatal(err)
			}
			if got := inboxValue(t, dir); first != "" && got != first {
				t.Fatal("recovery replaced the first complete inbox password")
			}
			if err := validateCredentials(dir); err != nil {
				t.Fatal(err)
			}
			after := readInstall(t, dir)
			for name, value := range before {
				if after[name] != value {
					t.Fatalf("setup changed %s", name)
				}
			}
		})
	}
}

func TestConcurrentSetupProcessesPublishOnce(t *testing.T) {
	dir := installWithoutInbox(t)
	first := startSetup(t, dir, "staged")
	first.reach(t, "staged")
	second := startSetup(t, dir, "")
	// The second setup waits on the install's lock while the first holds
	// its staged password.
	waitForLockWaiter(t, second.cmd.Process.Pid)
	if _, err := os.Lstat(filepath.Join(dir, ".private", inboxName)); !os.IsNotExist(err) {
		t.Fatal("an inbox password appeared before the first setup's rename")
	}
	firstLines := first.finish(t)
	published := inboxValue(t, dir)
	secondLines := second.finish(t)

	count := 0
	for _, line := range append(append([]string{}, firstLines...), secondLines...) {
		if line == "published" {
			count++
		}
	}
	if count != 1 {
		t.Fatalf("published %d times: first %v, second %v", count, firstLines, secondLines)
	}
	for _, line := range secondLines {
		if line == "staged" {
			t.Fatalf("the second setup staged a password: %v", secondLines)
		}
	}
	if inboxValue(t, dir) != published {
		t.Fatal("the second setup replaced the published inbox password")
	}
}

// waitForLockWaiter waits until /proc/locks shows pid blocked on a flock.
func waitForLockWaiter(t *testing.T, pid int) {
	t.Helper()
	deadline := time.Now().Add(time.Minute)
	want := strconv.Itoa(pid)
	for time.Now().Before(deadline) {
		data, err := os.ReadFile("/proc/locks")
		if err != nil {
			t.Fatal(err)
		}
		for _, line := range strings.Split(string(data), "\n") {
			fields := strings.Fields(line)
			// "N: -> FLOCK ADVISORY WRITE <pid> ..."
			if len(fields) > 5 && fields[1] == "->" && fields[2] == "FLOCK" && fields[5] == want {
				return
			}
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatalf("setup %d never waited on the install's lock", pid)
}
