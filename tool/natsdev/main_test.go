package main

import (
	"bufio"
	"bytes"
	"context"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync/atomic"
	"syscall"
	"testing"
	"time"

	"github.com/nats-io/nats-server/v2/logger"
	"github.com/nats-io/nats-server/v2/server"
	"github.com/nats-io/nats.go"
	"github.com/nats-io/nats.go/jetstream"
)

const testSubject = "correlia.v1.ev.demo"

func TestNatsDevSubprocess(t *testing.T) {
	if os.Getenv("CORRELIA_NATSDEV_TEST_CHILD") != "1" {
		return
	}
	for i, arg := range os.Args {
		if arg == "--" {
			os.Args = append(os.Args[:1], os.Args[i+1:]...)
			main()
			os.Exit(0)
		}
	}
	os.Exit(125)
}

func child(t *testing.T, args ...string) *exec.Cmd {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	t.Cleanup(cancel)
	cmd := exec.CommandContext(ctx, os.Args[0], append([]string{"-test.run=^TestNatsDevSubprocess$", "--"}, args...)...)
	cmd.Env = append(os.Environ(), "CORRELIA_NATSDEV_TEST_CHILD=1")
	return cmd
}

func broker(t *testing.T, useJetstream bool) (string, *nats.Conn, jetstream.JetStream, context.Context) {
	t.Helper()
	s, err := server.NewServer(&server.Options{Host: "127.0.0.1", Port: server.RANDOM_PORT, JetStream: useJetstream, StoreDir: t.TempDir(), NoSigs: true})
	must(t, err)
	go s.Start()
	t.Cleanup(func() { s.Shutdown(); s.WaitForShutdown() })
	if !s.ReadyForConnections(10 * time.Second) {
		t.Fatal("private broker did not start")
	}
	url := s.ClientURL()
	nc, err := nats.Connect(url, nats.NoReconnect())
	must(t, err)
	t.Cleanup(nc.Close)
	js, err := jetstream.New(nc)
	must(t, err)
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	t.Cleanup(cancel)
	return url, nc, js, ctx
}

func events(t *testing.T, count int) (string, jetstream.JetStream, jetstream.Stream, context.Context) {
	t.Helper()
	url, _, js, ctx := broker(t, true)
	s, err := js.CreateStream(ctx, jetstream.StreamConfig{Name: "CORRELIA_EVENTS", Subjects: []string{"correlia.v1.ev.>"}})
	must(t, err)
	for i := 1; i <= count; i++ {
		_, err := js.Publish(ctx, testSubject, []byte(fmt.Sprintf(`{"n":%d}`, i)))
		must(t, err)
	}
	return url, js, s, ctx
}

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

func rows(t *testing.T, body string, sequence ...int) {
	t.Helper()
	var want strings.Builder
	for _, n := range sequence {
		fmt.Fprintf(&want, "%s {\"n\":%d}\n", testSubject, n)
	}
	if body != want.String() {
		t.Fatalf("got rows %q; want %q", body, want.String())
	}
}

func TestConsumePublishedBeforeStart(t *testing.T) {
	url, _, _, _ := events(t, 3)
	result, err := child(t, "consume", "--url", url, "--count", "2").CombinedOutput()
	if err != nil {
		t.Fatalf("%v: %s", err, result)
	}
	rows(t, string(result), 1, 2)
}

func TestConsumeCountShortfall(t *testing.T) {
	url, _, _, _ := events(t, 2)
	var stdout, stderr bytes.Buffer
	cmd := child(t, "consume", "--url", url, "--count", "3", "--deadline", "3s")
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	if err := cmd.Run(); err == nil || !strings.Contains(stderr.String(), "2 of 3") {
		t.Fatalf("got exit %v and stderr %q", err, stderr.String())
	}
	rows(t, stdout.String(), 1, 2)
}

func TestConsumeSnapshotExcludesLaterPublishes(t *testing.T) {
	_, js, _, ctx := events(t, 2)
	captured, err := js.Stream(ctx, eventStream)
	must(t, err)
	watermark := captured.CachedInfo().State
	_, err = js.Publish(ctx, testSubject, []byte(`{"n":3}`))
	must(t, err)
	var out bytes.Buffer
	_, err = readOrdered(ctx, captured, watermark.FirstSeq, watermark.LastSeq, watermark.Msgs, &out, false)
	must(t, err)
	rows(t, out.String(), 1, 2)
}

func TestConsumeWithSequenceReportsActualStreamSequence(t *testing.T) {
	url, _, stream, ctx := events(t, 3)
	must(t, stream.DeleteMsg(ctx, 2))
	result, err := child(t, "consume", "--url", url, "--with-sequence").CombinedOutput()
	if err != nil {
		t.Fatalf("%v: %s", err, result)
	}
	want := fmt.Sprintf("1 %s {\"n\":1}\n3 %s {\"n\":3}\n", testSubject, testSubject)
	if string(result) != want {
		t.Fatalf("got %q; want %q", result, want)
	}
}

func TestConsumeSnapshotWithInteriorAndTailGaps(t *testing.T) {
	url, _, stream, ctx := events(t, 5)
	must(t, stream.DeleteMsg(ctx, 2))
	must(t, stream.DeleteMsg(ctx, 5))
	result, err := child(t, "consume", "--url", url).CombinedOutput()
	if err != nil {
		t.Fatalf("%v: %s", err, result)
	}
	rows(t, string(result), 1, 3, 4)
}

func TestConsumeEmptySnapshot(t *testing.T) {
	url, _, _, _ := events(t, 0)
	result, err := child(t, "consume", "--url", url).CombinedOutput()
	if err != nil {
		t.Fatalf("%v: %s", err, result)
	}
	rows(t, string(result))
}

func TestConsumeDeletedSnapshotRowCannotBeReplaced(t *testing.T) {
	// Use the pinned broker for actual deletion, not a fake consumer cursor.
	_, js, stream, ctx := events(t, 4)
	captured, err := js.Stream(ctx, "CORRELIA_EVENTS")
	must(t, err)
	watermark := captured.CachedInfo().State
	must(t, stream.DeleteMsg(ctx, 2))
	_, err = js.Publish(ctx, testSubject, []byte(`{"n":5}`))
	must(t, err)
	var out bytes.Buffer
	read, err := readOrdered(ctx, captured, watermark.FirstSeq, watermark.LastSeq, watermark.Msgs, &out, false)
	if err == nil || read != 3 {
		t.Fatalf("got %d rows and %v; later publication must not fill the hole", read, err)
	}
	rows(t, out.String(), 1, 3, 4)
}

func filledPipe(t *testing.T) *os.File {
	t.Helper()
	r, w, err := os.Pipe()
	must(t, err)
	t.Cleanup(func() { r.Close(); w.Close() })
	fd := int(w.Fd())
	must(t, syscall.SetNonblock(fd, true))
	var block [4096]byte
	for {
		if _, err := syscall.Write(fd, block[:]); err != nil {
			if err != syscall.EAGAIN {
				t.Fatal(err)
			}
			break
		}
	}
	must(t, syscall.SetNonblock(fd, false))
	return w
}

func TestConsumeExitsWithBothOutputPipesFull(t *testing.T) {
	url, _, _, _ := events(t, 1)
	cmd := child(t, "consume", "--url", url, "--deadline", "3s")
	cmd.Stdout, cmd.Stderr = filledPipe(t), filledPipe(t)
	err := cmd.Run()
	if err == nil || cmd.ProcessState.ExitCode() != 1 {
		t.Fatalf("got %v; expected non-zero exit without the hang guard", err)
	}
}

func TestServeCapsJetStreamAndRecordsOnlyStoppedBroker(t *testing.T) {
	dir := t.TempDir()
	stop := filepath.Join(dir, "attempt.stop")
	const capBytes int64 = 32 << 20
	cmd := child(t, "serve", "--store", filepath.Join(dir, "store"),
		"--max-store", fmt.Sprint(capBytes), "--shutdown-receipt", stop, "--attempt-token", "run:broker")
	lease, err := cmd.StdinPipe()
	must(t, err)
	defer lease.Close()
	stdout, err := cmd.StdoutPipe()
	must(t, err)
	must(t, cmd.Start())
	t.Cleanup(func() {
		if cmd.ProcessState == nil {
			lease.Close()
			cmd.Process.Kill()
			cmd.Wait()
		}
	})
	lines := bufio.NewScanner(stdout)
	if !lines.Scan() || !strings.HasPrefix(lines.Text(), "ready nats://127.0.0.1:") {
		t.Fatalf("no readiness announcement: %q, %v", lines.Text(), lines.Err())
	}
	url := strings.TrimPrefix(lines.Text(), "ready ")
	if _, err := os.Stat(stop); !os.IsNotExist(err) {
		t.Fatalf("stop proof before shutdown: %v", err)
	}
	nc, err := nats.Connect(url, nats.NoReconnect())
	must(t, err)
	defer nc.Close()
	js, err := jetstream.New(nc)
	must(t, err)
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	reservation := jetstream.StreamConfig{Name: eventStream, Subjects: []string{"correlia.v1.ev.>"}, MaxBytes: capBytes + 1}
	if _, err := js.CreateStream(ctx, reservation); err == nil || !strings.Contains(err.Error(), "storage resources") {
		t.Fatalf("reservation over the server's file cap should fail; got %v", err)
	}
	reservation.MaxBytes = capBytes / 2
	if _, err := js.CreateStream(ctx, reservation); err != nil {
		t.Fatalf("reservation below the cap should succeed: %v", err)
	}
	must(t, lease.Close())
	must(t, cmd.Wait())
	record, err := os.ReadFile(stop)
	must(t, err)
	if string(record) != "{\"attempt\":\"run:broker\"}\n" {
		t.Fatalf("wrong stop proof: %q", record)
	}
	replacement, err := net.Listen("tcp4", strings.TrimPrefix(url, "nats://"))
	must(t, err)
	must(t, replacement.Close())
}

func TestServeEOFDuringJetStreamStartupJoinsBrokerBeforeReceipt(t *testing.T) {
	qualifyEarlyBrokerStop(t, brokerReadyLimit)
}

func TestServeReadinessTimeoutReturnsFailureAfterProvedBrokerShutdown(t *testing.T) {
	qualifyEarlyBrokerStop(t, 0)
}

func qualifyEarlyBrokerStop(t *testing.T, readyLimit time.Duration) {
	t.Helper()
	dir := t.TempDir()
	stop := filepath.Join(dir, "attempt.stop")
	s, err := server.NewServer(&server.Options{
		Host: "127.0.0.1", Port: server.RANDOM_PORT, JetStream: true,
		StoreDir: filepath.Join(dir, "store"), NoSigs: true,
	})
	must(t, err)
	block := make(chan struct{})
	gate := &jetStreamStartupGate{
		Logger:  logger.NewTestLogger("natsdev", false),
		startup: make(chan struct{}),
		resume:  block,
	}
	s.SetLogger(gate, false, false)
	lease, cancel := context.WithCancel(context.Background())
	defer cancel()
	stdin, parent := io.Pipe()
	defer stdin.Close()
	defer parent.Close()
	watchEOF(stdin, cancel)
	var out bytes.Buffer
	done := make(chan error, 1)
	go func() { done <- serveBroker(lease, s, &out, stop, "run:broker", readyLimit, brokerStopLimit) }()
	guard := time.NewTimer(20 * time.Second)
	defer guard.Stop()
	select {
	case <-gate.startup:
	case err := <-done:
		t.Fatalf("broker stopped before its JetStream startup boundary: %v", err)
	case <-guard.C:
		t.Fatal("broker did not reach JetStream startup")
	}
	must(t, parent.Close())
	<-lease.Done()
	close(block)
	select {
	case err := <-done:
		if readyLimit > 0 {
			must(t, err)
		} else if err == nil || !strings.Contains(err.Error(), "did not become ready") {
			t.Fatalf("the readiness failure was lost after a clean stop: %v", err)
		}
	case <-guard.C:
		t.Fatal("broker did not stop after EOF and startup completion")
	}
	if gate.earlyShutdown.Load() || !gate.startReturned.Load() {
		t.Fatal("broker shutdown raced its startup")
	}
	if out.Len() != 0 {
		t.Fatalf("cancelled startup announced readiness: %s", &out)
	}
	proof, err := os.ReadFile(stop)
	must(t, err)
	if string(proof) != "{\"attempt\":\"run:broker\"}\n" {
		t.Fatalf("wrong stop proof: %q", proof)
	}
	replacement, err := net.Listen("tcp4", strings.TrimPrefix(s.ClientURL(), "nats://"))
	must(t, err)
	must(t, replacement.Close())
}

type jetStreamStartupGate struct {
	server.Logger
	startup       chan struct{}
	resume        <-chan struct{}
	listening     atomic.Bool
	earlyShutdown atomic.Bool
	startReturned atomic.Bool
}

func (g *jetStreamStartupGate) Noticef(format string, args ...any) {
	switch format {
	case "Starting JetStream":
		close(g.startup)
		<-g.resume
	case "Listening for client connections on %s":
		g.listening.Store(true)
	case "Initiating Shutdown...":
		g.earlyShutdown.Store(!g.listening.Load())
	case "Server is ready":
		g.startReturned.Store(true)
	}
	g.Logger.Noticef(format, args...)
}

func TestUnmanagedStreamCompletesAfterStdinEOF(t *testing.T) {
	streamStartsWith(t, false)
}

func TestManagedStreamCompletesWithStdinOpen(t *testing.T) {
	streamStartsWith(t, true)
}

func streamStartsWith(t *testing.T, managed bool) {
	t.Helper()
	url, _, js, ctx := broker(t, true)
	args := []string{"stream", "--url", url}
	if managed {
		args = append(args, "--exit-on-stdin-close")
	}
	cmd := child(t, args...)
	lease, err := cmd.StdinPipe()
	must(t, err)
	defer lease.Close()
	if !managed {
		must(t, lease.Close())
	}
	out, err := cmd.CombinedOutput()
	if err != nil || string(out) != "stream CORRELIA_EVENTS\n" {
		t.Fatalf("got %q, %v", out, err)
	}
	_, err = js.Stream(ctx, "CORRELIA_EVENTS")
	must(t, err)
}

func TestManagedStreamEOFClosesStalledNegotiation(t *testing.T) {
	l, err := net.ListenTCP("tcp4", &net.TCPAddr{IP: net.IPv4(127, 0, 0, 1)})
	must(t, err)
	t.Cleanup(func() { l.Close() })
	must(t, l.SetDeadline(time.Now().Add(15*time.Second)))
	cmd, lease, stdout := managedStream(t, "nats://"+l.Addr().String())
	peer, err := l.AcceptTCP()
	must(t, err)
	defer peer.Close()
	must(t, lease.Close())
	must(t, peer.SetReadDeadline(time.Now().Add(15*time.Second)))
	if _, err := peer.Read(make([]byte, 1)); err != io.EOF {
		t.Fatalf("no EOF from stalled NATS handshake: %v", err)
	}
	must(t, cmd.Wait())
	if stdout.Len() != 0 {
		t.Fatalf("canceled stream reported success: %q", stdout)
	}
}

func TestManagedStreamEOFClosesPendingRequest(t *testing.T) {
	url, nc, _, ctx := broker(t, false)
	sub, err := nc.SubscribeSync("$JS.API.>")
	must(t, err)
	must(t, nc.FlushTimeout(5*time.Second))
	cmd, lease, stdout := managedStream(t, url)
	_, err = sub.NextMsgWithContext(ctx)
	must(t, err)
	must(t, lease.Close())
	must(t, cmd.Wait())
	if stdout.Len() != 0 {
		t.Fatalf("canceled setup reported success: %q", stdout)
	}
}

func managedStream(t *testing.T, url string) (*exec.Cmd, io.WriteCloser, *bytes.Buffer) {
	t.Helper()
	cmd := child(t, "stream", "--url", url, "--exit-on-stdin-close")
	lease, err := cmd.StdinPipe()
	must(t, err)
	stdout := &bytes.Buffer{}
	cmd.Stdout = stdout
	cmd.Stderr = os.Stderr
	must(t, cmd.Start())
	t.Cleanup(func() {
		lease.Close()
		if cmd.ProcessState == nil {
			cmd.Process.Kill()
			cmd.Wait()
		}
	})
	return cmd, lease, stdout
}
