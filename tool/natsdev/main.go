package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"time"

	"github.com/nats-io/nats-server/v2/server"
	"github.com/nats-io/nats.go"
	"github.com/nats-io/nats.go/jetstream"
)

// Leave time for the guard to finish draining logs within its 30s EOF grace.
const brokerReadyLimit = 10 * time.Second
const brokerStopLimit = 15 * time.Second

func main() {
	if len(os.Args) > 1 && os.Args[1] == "consume" {
		os.Exit(consume(os.Args[2:], os.Stdout, os.Stderr))
	}
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(args []string) error {
	if len(args) == 0 {
		return errors.New("usage: natsdev serve|stream|sub|consume")
	}
	switch args[0] {
	case "serve":
		return serve(args[1:])
	case "stream":
		return stream(args[1:])
	case "sub":
		return sub(args[1:])
	default:
		return fmt.Errorf("unknown command %q", args[0])
	}
}

func serve(args []string) error {
	flags := flag.NewFlagSet("serve", flag.ContinueOnError)
	port := flags.Int("port", 0, "loopback port (0 selects a free port)")
	store := flags.String("store", "", "private JetStream storage directory")
	token := flags.String("token", os.Getenv("CORRELIA_NATSDEV_TOKEN"), "test-server authentication token")
	ready := flags.Duration("ready-limit", brokerReadyLimit, "broker startup guard")
	stop := flags.Duration("stop-limit", brokerStopLimit, "broker shutdown guard")
	maxPayload := flags.Int("max-payload", 0, "test-server payload limit (0 uses the server default)")
	maxStore := flags.Int64("max-store", 1<<30, "maximum JetStream file storage in bytes")
	stopFile := flags.String("shutdown-receipt", "", "private demo receipt path")
	attempt := flags.String("attempt-token", "", "private demo attempt token")
	caFile := flags.String("demo-tls-ca", "", "write the run's public CA and require TLS")
	if err := flags.Parse(args); err != nil {
		return err
	}
	if flags.NArg() != 0 || *store == "" || *port < 0 || *port > 65535 ||
		*maxPayload < 0 || int64(*maxPayload) > 1<<31-1 || *maxStore <= 0 || *ready <= 0 || *stop <= 0 ||
		(*stopFile == "") != (*attempt == "") {
		return errors.New("serve requires --store, valid limits, and both or neither demo receipt options")
	}
	lease, release := context.WithCancel(context.Background())
	defer release()
	var intentional atomic.Bool
	if *stopFile != "" {
		watchBrokerLease(os.Stdin, release, &intentional)
	} else {
		watchEOF(os.Stdin, release)
	}
	if err := os.MkdirAll(*store, 0700); err != nil {
		return fmt.Errorf("NATS storage: %w", err)
	}
	listenPort := *port
	if listenPort == 0 {
		listenPort = server.RANDOM_PORT
	}
	options := &server.Options{
		Host: "127.0.0.1", Port: listenPort, JetStream: true,
		NoSigs:       *stopFile != "", // A private broker's stdin lease owns orderly shutdown.
		LogSizeLimit: 1 << 20, LogMaxFiles: 2,
		StoreDir: *store, LogFile: filepath.Join(*store, "nats.log"),
		JetStreamMaxMemory: 64 << 20, JetStreamMaxStore: *maxStore,
		Authorization: *token, MaxPayload: int32(*maxPayload),
	}
	if *caFile != "" {
		var err error
		options.TLSConfig, err = demoTLS(*caFile)
		if err != nil {
			return fmt.Errorf("NATS startup: private TLS: %w", err)
		}
	}
	s, err := server.NewServer(options)
	if err != nil {
		return fmt.Errorf("NATS startup: %w", err)
	}
	s.ConfigureLogger()
	return serveBroker(lease, s, os.Stdout, *stopFile, *attempt, &intentional, *ready, *stop)
}

func serveBroker(lease context.Context, s *server.Server, stdout io.Writer, stopFile, attempt string, intentional *atomic.Bool, readyLimit, stopLimit time.Duration) error {
	readyDeadline := time.Now().Add(readyLimit)
	started := make(chan struct{})
	go func() {
		defer close(started)
		s.Start()
	}()
	// Do not race Shutdown with JetStream recovery, even when EOF is already
	// pending. A missed readiness deadline still gets an orderly stop budget.
	ready := brokerReadyBefore(s, readyDeadline)
	var result error
	if ready {
		writeErr := writeUntil(lease, func() error {
			_, err := fmt.Fprintf(stdout, "ready %s\n", s.ClientURL())
			return err
		})
		if writeErr != nil && lease.Err() == nil {
			result = writeErr
		} else {
			<-lease.Done()
		}
	} else {
		result = errors.New("NATS startup: server did not become ready; see nats.log")
	}

	stopDeadline := time.Now().Add(stopLimit)
	if !ready && !brokerReadyBefore(s, stopDeadline) {
		return errors.Join(result, errors.New("NATS shutdown: startup did not reach a safe stop boundary"))
	}
	stopped := make(chan struct{})
	go func() {
		s.Shutdown()
		s.WaitForShutdown()
		<-started
		close(stopped)
	}()
	ctx, cancel := context.WithDeadline(context.Background(), stopDeadline)
	defer cancel()
	select {
	case <-ctx.Done():
		return errors.Join(result, errors.New("NATS shutdown: broker did not stop in time"))
	case <-stopped:
		if stopFile != "" {
			result = errors.Join(result, writeReceipt(stopFile, attempt, result == nil && intentional != nil && intentional.Load()))
		}
		return result
	}
}

func brokerReadyBefore(s *server.Server, deadline time.Time) bool {
	left := time.Until(deadline)
	return left > 0 && s.ReadyForConnections(left)
}

func watchEOF(input io.Reader, cancel context.CancelFunc) {
	go func() {
		_, _ = io.Copy(io.Discard, input)
		cancel()
	}()
}

const brokerStopCommand = "stop\n"

func watchBrokerLease(input io.Reader, cancel context.CancelFunc, intentional *atomic.Bool) {
	go func() {
		command, err := io.ReadAll(io.LimitReader(input, int64(len(brokerStopCommand)+1)))
		intentional.Store(err == nil && string(command) == brokerStopCommand)
		cancel()
	}()
}

func writeReceipt(path, attempt string, intentional bool) error {
	f, err := os.CreateTemp(filepath.Dir(path), ".nats-stop-")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	err = json.NewEncoder(f).Encode(struct {
		Attempt     string `json:"attempt"`
		Intentional bool   `json:"intentional,omitempty"`
	}{attempt, intentional})
	if err == nil {
		err = f.Sync()
	}
	if closeErr := f.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		return err
	}
	return os.Rename(f.Name(), path)
}

func connect(args []string, name string) (*nats.Conn, *flag.FlagSet, error) {
	flags := flag.NewFlagSet(name, flag.ContinueOnError)
	url := flags.String("url", "", "NATS server URL")
	if err := flags.Parse(args); err != nil {
		return nil, nil, err
	}
	if *url == "" || flags.NArg() != 0 {
		return nil, nil, fmt.Errorf("%s requires --url", name)
	}
	nc, err := nats.Connect(*url, nats.Timeout(5*time.Second), nats.NoReconnect())
	if err != nil {
		return nil, nil, fmt.Errorf("connect: %w", err)
	}
	return nc, flags, nil
}

func stream(args []string) error {
	flags := flag.NewFlagSet("stream", flag.ContinueOnError)
	url := flags.String("url", "", "NATS server URL")
	caFile := flags.String("tls-ca", "", "public CA file for this TLS server")
	managed := flags.Bool("exit-on-stdin-close", false, "cancel setup when stdin closes")
	limit := flags.Duration("setup-limit", 10*time.Second, "stream setup guard")
	hold := flags.String("hold-before-setup", "", "test setup barrier (managed only)")
	if err := flags.Parse(args); err != nil {
		return err
	}
	if *url == "" || flags.NArg() != 0 || *limit <= 0 || (*hold != "" && !*managed) {
		return errors.New("stream requires --url, a positive limit and a managed barrier")
	}
	if !*managed {
		nc, err := connectNats(*url, *caFile, nats.Timeout(5*time.Second), nats.Token(os.Getenv("CORRELIA_NATSDEV_TOKEN")))
		if err != nil {
			return err
		}
		defer nc.Close()
		ctx, cancel := context.WithTimeout(context.Background(), *limit)
		defer cancel()
		if err := setupStream(ctx, nc); err != nil {
			return err
		}
		return reportStream(ctx, os.Stdout)
	}
	return streamWithLease(os.Stdin, os.Stdout, *limit, func(ctx context.Context) error {
		if *hold != "" {
			barrier, err := (&net.Dialer{}).DialContext(ctx, "unix", *hold)
			if err != nil {
				return err
			}
			defer barrier.Close()
			stop := context.AfterFunc(ctx, func() { barrier.Close() })
			defer stop()
			if _, err = io.ReadFull(barrier, make([]byte, 1)); err != nil {
				return err
			}
		}
		nc, err := connectWithin(ctx, *url, *caFile, nats.Token(os.Getenv("CORRELIA_NATSDEV_TOKEN")))
		if err != nil {
			return err
		}
		defer nc.Close()
		return setupStream(ctx, nc)
	})
}

func streamWithLease(input io.Reader, stdout io.Writer, limit time.Duration, setup func(context.Context) error) error {
	ctx, cancel := context.WithTimeout(context.Background(), limit)
	defer cancel()
	var decided atomic.Bool
	watchEOF(input, func() {
		if decided.CompareAndSwap(false, true) {
			cancel()
		}
	})
	err := setup(ctx)
	// Only the winner can cancel or report completion. The original
	// deadline still bounds the write after completion wins.
	if !decided.CompareAndSwap(false, true) {
		return nil
	}
	if err != nil {
		return err
	}
	return reportStream(ctx, stdout)
}

func setupStream(ctx context.Context, nc *nats.Conn) error {
	js, err := jetstream.New(nc)
	if err != nil {
		return err
	}
	_, err = js.CreateOrUpdateStream(ctx, jetstream.StreamConfig{
		Name: eventStream, Subjects: []string{"correlia.v1.ev.>", "correlia.v1.incident.>"},
		Duplicates: 10 * time.Minute,
	})
	if err != nil {
		return fmt.Errorf("create stream: %w", err)
	}
	return nil
}

func reportStream(ctx context.Context, stdout io.Writer) error {
	return writeUntil(ctx, func() error {
		_, err := fmt.Fprintln(stdout, "stream "+eventStream)
		return err
	})
}

func sub(args []string) error {
	nc, _, err := connect(args, "sub")
	if err != nil {
		return err
	}
	defer nc.Close()
	subscription, err := nc.SubscribeSync("correlia.v1.>")
	if err != nil {
		return err
	}
	if err := subscription.SetPendingLimits(1024, 8<<20); err != nil {
		return err
	}
	if err := nc.FlushTimeout(5 * time.Second); err != nil {
		return err
	}
	fmt.Println("ready")
	for {
		msg, err := subscription.NextMsgWithContext(context.Background())
		if err != nil {
			return err
		}
		if strings.HasPrefix(msg.Subject, "correlia.v1.ev.") || strings.HasPrefix(msg.Subject, "correlia.v1.incident.") {
			fmt.Printf("%s %s\n", msg.Subject, msg.Data)
		}
	}
}
