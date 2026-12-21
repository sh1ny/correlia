package main

import (
	"bufio"
	"bytes"
	"context"
	"errors"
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
	"testing/synctest"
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
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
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
	watermark := retainedWindow(captured.CachedInfo())
	_, err = js.Publish(ctx, testSubject, []byte(`{"n":3}`))
	must(t, err)
	var out bytes.Buffer
	_, err = readOrdered(ctx, captured, watermark, &out, false)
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
	watermark := retainedWindow(captured.CachedInfo())
	must(t, stream.DeleteMsg(ctx, 2))
	_, err = js.Publish(ctx, testSubject, []byte(`{"n":5}`))
	must(t, err)
	var out bytes.Buffer
	read, err := readOrdered(ctx, captured, watermark, &out, false)
	if err == nil || read != 3 {
		t.Fatalf("got %d rows and %v; later publication must not fill the hole", read, err)
	}
	rows(t, out.String(), 1, 3, 4)
}

func TestConsumeSnapshotRejectsRecreatedStreamBeforeSetup(t *testing.T) {
	_, js, _, ctx := events(t, 2)
	captured, err := js.Stream(ctx, eventStream)
	must(t, err)
	info := captured.CachedInfo()
	must(t, recreateTestStream(ctx, js, info, "replacement"))
	var out bytes.Buffer
	read, err := readOrdered(ctx, captured, retainedWindow(info), &out, false)
	if err == nil || !strings.Contains(err.Error(), "stream generation changed after setup") || read != 0 || out.Len() != 0 {
		t.Fatalf("read %d, error %v, output %q", read, err, &out)
	}
}

func TestConsumeSnapshotRejectsReplacementRowAfterConsumerReset(t *testing.T) {
	_, js, stream, ctx := events(t, 2)
	captured, err := js.Stream(ctx, eventStream)
	must(t, err)
	info := captured.CachedInfo()
	// The original second row cannot already be buffered by the pull client.
	must(t, stream.DeleteMsg(ctx, 2))
	first := fmt.Sprintf("%s {\"n\":1}\n", testSubject)
	var out bytes.Buffer
	duringWrite := rowWriter(func(row []byte) (int, error) {
		n, writeErr := out.Write(row)
		if writeErr == nil && out.String() == first {
			writeErr = recreateTestStream(ctx, js, info, "replacement")
		}
		return n, writeErr
	})
	read, err := readOrdered(ctx, captured, retainedWindow(info), duringWrite, false)
	if err == nil || !strings.Contains(err.Error(), "stream generation changed before row 2") || read != 1 {
		t.Fatalf("read %d, error %v; want one row then the generation check on sequence 2", read, err)
	}
	rows(t, out.String(), 1)
}

func TestConsumeSnapshotRechecksGenerationAfterFinalWrite(t *testing.T) {
	_, js, _, ctx := events(t, 1)
	captured, err := js.Stream(ctx, eventStream)
	must(t, err)
	info := captured.CachedInfo()
	var out bytes.Buffer
	writer := rowWriter(func(row []byte) (int, error) {
		n, err := out.Write(row)
		if err == nil {
			err = recreateTestStream(ctx, js, info, "replacement")
		}
		return n, err
	})
	read, err := readOrdered(ctx, captured, retainedWindow(info), writer, false)
	if err == nil || !strings.Contains(err.Error(), "stream generation changed") || read != 1 {
		t.Fatalf("read %d, error %v; want a failed snapshot even though the last row was written", read, err)
	}
	rows(t, out.String(), 1)
}

type rowWriter func([]byte) (int, error)

func (write rowWriter) Write(data []byte) (int, error) { return write(data) }

func recreateTestStream(ctx context.Context, js jetstream.JetStream, captured *jetstream.StreamInfo, payload string) error {
	if err := js.DeleteStream(ctx, eventStream); err != nil {
		return err
	}
	replacement, err := js.CreateStream(ctx, captured.Config)
	if err != nil {
		return err
	}
	if replacement.CachedInfo().Created.Equal(captured.Created) {
		return errors.New("immediate recreation reused the full stream creation timestamp")
	}
	for seq := uint64(1); seq <= captured.State.Msgs; seq++ {
		ack, err := js.Publish(ctx, testSubject, []byte(fmt.Sprintf(`{"%s":%d}`, payload, seq)))
		if err != nil {
			return err
		}
		if ack.Sequence != seq {
			return fmt.Errorf("replacement sequence %d; expected %d", ack.Sequence, seq)
		}
	}
	return nil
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

func TestConsumeHonorsConfiguredDeadlineWithBothWritersBlocked(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		const budget = 3 * time.Second
		release := make(chan struct{})
		defer close(release)
		rows, messages := make(chan string, 1), make(chan string, 1)
		block := func(entered chan<- string) rowWriter {
			return func(p []byte) (int, error) {
				entered <- string(p)
				<-release
				return len(p), nil
			}
		}
		start := time.Now()
		exited := make(chan int, 1)
		go func() {
			exited <- consumeWithRead(
				[]string{"--url", "nats://unused", "--deadline", budget.String()},
				block(rows), block(messages),
				func(ctx context.Context, _, _ string, _ bool, _ uint64, out io.Writer, sequence bool) error {
					return writeRow(ctx, out, sequence, 1, testSubject, []byte(`{"n":1}`))
				},
			)
		}()
		select {
		case row := <-rows:
			if row != testSubject+" {\"n\":1}\n" {
				t.Fatalf("unexpected row write: %q", row)
			}
		case status := <-exited:
			t.Fatalf("consume exited %d without attempting a row write", status)
		}
		select {
		case diagnostic := <-messages:
			if !strings.Contains(diagnostic, "deadline") {
				t.Fatalf("expected deadline diagnostic, got %q", diagnostic)
			}
		case status := <-exited:
			t.Fatalf("consume exited %d without attempting a diagnostic write", status)
		}
		if code, elapsed := <-exited, time.Since(start); code != 1 || elapsed != budget {
			t.Fatalf("consume exited %d after %v with both writers still blocked; want 1 after %v", code, elapsed, budget)
		}
	})
}

func TestManagedBrokerReceiptDistinguishesIntentionalStopFromBareEOF(t *testing.T) {
	for _, tc := range []struct {
		stdin       string
		intentional bool
	}{
		{brokerStopCommand, true},
		{"", false},
		{"stop\nextra", false},
	} {
		dir := t.TempDir()
		stop := filepath.Join(dir, "owned.stop")
		cmd := child(t, "serve", "--store", filepath.Join(dir, "store"),
			"--shutdown-receipt", stop, "--attempt-token", "owned:jetstream")
		out, err := cmd.StdoutPipe()
		must(t, err)
		input, err := cmd.StdinPipe()
		must(t, err)
		must(t, cmd.Start())
		line, err := bufio.NewReader(out).ReadString('\n')
		must(t, err)
		if !strings.HasPrefix(line, "ready ") {
			t.Fatalf("unexpected broker startup output: %q", line)
		}
		_, err = io.WriteString(input, tc.stdin)
		must(t, err)
		must(t, input.Close())
		must(t, cmd.Wait())
		proof, err := os.ReadFile(stop)
		must(t, err)
		want := "{\"attempt\":\"owned:jetstream\"}\n"
		if tc.intentional {
			want = "{\"attempt\":\"owned:jetstream\",\"intentional\":true}\n"
		}
		if string(proof) != want {
			t.Fatalf("stdin %q: proof %s; want %s", tc.stdin, proof, want)
		}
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
	go func() { done <- serveBroker(lease, s, &out, stop, "run:broker", nil, readyLimit, brokerStopLimit) }()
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

func TestManagedStreamDecidesBeforeReporting(t *testing.T) {
	t.Run("EOF wins before setup returns", func(t *testing.T) {
		input, lease := io.Pipe()
		defer input.Close()
		defer lease.Close()
		var output bytes.Buffer
		must(t, streamWithLease(input, &output, 10*time.Second, func(ctx context.Context) error {
			must(t, lease.Close())
			<-ctx.Done()
			if !errors.Is(ctx.Err(), context.Canceled) {
				t.Fatal("stdin EOF did not cancel setup")
			}
			return nil // Setup succeeded concurrently with EOF.
		}))
		if output.Len() != 0 {
			t.Fatalf("EOF won but setup reported %q", &output)
		}
	})

	t.Run("setup wins before output begins", func(t *testing.T) {
		synctest.Test(t, func(t *testing.T) {
			input, lease := io.Pipe()
			defer input.Close()
			defer lease.Close()
			var output bytes.Buffer
			var setupCtx context.Context
			var errAtWrite error
			err := streamWithLease(input, rowWriter(func(p []byte) (int, error) {
				if err := lease.Close(); err != nil {
					return 0, err
				}
				synctest.Wait() // The watcher observes EOF before any bytes are written.
				errAtWrite = setupCtx.Err()
				return output.Write(p)
			}), 10*time.Second, func(ctx context.Context) error {
				setupCtx = ctx
				return nil
			})
			must(t, err)
			if errAtWrite != nil || output.String() != "stream CORRELIA_EVENTS\n" {
				t.Fatalf("setup won but writer saw %v and %q", errAtWrite, &output)
			}
		})
	})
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
