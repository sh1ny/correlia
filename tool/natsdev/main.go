package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"time"

	"github.com/nats-io/nats-server/v2/server"
	"github.com/nats-io/nats.go"
	"github.com/nats-io/nats.go/jetstream"
)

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
	token := flags.String("token", "", "test-server authentication token")
	maxPayload := flags.Int("max-payload", 0, "test-server payload limit (0 uses the server default)")
	maxStore := flags.Int64("max-store", 1<<30, "maximum JetStream file storage in bytes")
	stopFile := flags.String("shutdown-receipt", "", "private demo receipt path")
	attempt := flags.String("attempt-token", "", "private demo attempt token")
	if err := flags.Parse(args); err != nil {
		return err
	}
	if flags.NArg() != 0 || *store == "" || *port < 0 || *port > 65535 ||
		*maxPayload < 0 || int64(*maxPayload) > 1<<31-1 || *maxStore <= 0 ||
		(*stopFile == "") != (*attempt == "") {
		return errors.New("serve requires --store, valid limits, and both or neither demo receipt options")
	}
	lease, release := context.WithCancel(context.Background())
	defer release()
	watchEOF(os.Stdin, release)
	if err := os.MkdirAll(*store, 0700); err != nil {
		return fmt.Errorf("NATS storage: %w", err)
	}
	listenPort := *port
	if listenPort == 0 {
		listenPort = server.RANDOM_PORT
	}
	s, err := server.NewServer(&server.Options{
		Host: "127.0.0.1", Port: listenPort, JetStream: true,
		NoSigs:       *stopFile != "", // A private broker's stdin lease owns orderly shutdown.
		LogSizeLimit: 1 << 20, LogMaxFiles: 2,
		StoreDir: *store, LogFile: filepath.Join(*store, "nats.log"),
		JetStreamMaxMemory: 64 << 20, JetStreamMaxStore: *maxStore,
		Authorization: *token, MaxPayload: int32(*maxPayload),
	})
	if err != nil {
		return fmt.Errorf("NATS startup: %w", err)
	}
	s.ConfigureLogger()
	return serveBroker(lease, s, os.Stdout, *stopFile, *attempt)
}

func serveBroker(lease context.Context, s *server.Server, stdout io.Writer, stopFile, attempt string) (result error) {
	started := make(chan struct{})
	go func() {
		defer close(started)
		s.Start()
	}()
	// EOF is recorded immediately, but Shutdown must not race the startup
	// and recovery work that precedes accepting connections.
	if !s.ReadyForConnections(10 * time.Second) {
		return errors.New("NATS startup: server did not become ready; see nats.log")
	}
	defer func() {
		s.Shutdown()
		s.WaitForShutdown()
		<-started
		if result == nil && stopFile != "" {
			result = writeReceipt(stopFile, attempt)
		}
	}()
	if err := writeUntil(lease, func() error {
		_, err := fmt.Fprintf(stdout, "ready %s\n", s.ClientURL())
		return err
	}); err != nil && lease.Err() == nil {
		return err
	}
	<-lease.Done()
	return nil
}

func watchEOF(input io.Reader, cancel context.CancelFunc) {
	go func() {
		_, _ = io.Copy(io.Discard, input)
		cancel()
	}()
}

func writeReceipt(path, attempt string) error {
	f, err := os.CreateTemp(filepath.Dir(path), ".nats-stop-")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	err = json.NewEncoder(f).Encode(map[string]string{"attempt": attempt})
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
	managed := flags.Bool("exit-on-stdin-close", false, "cancel setup when stdin closes")
	if err := flags.Parse(args); err != nil {
		return err
	}
	if *url == "" || flags.NArg() != 0 {
		return errors.New("stream requires --url")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if *managed {
		watchEOF(os.Stdin, cancel)
	}
	err := setupStream(ctx, *url)
	if *managed && errors.Is(ctx.Err(), context.Canceled) {
		return nil
	}
	return err
}

func setupStream(ctx context.Context, url string) error {
	nc, err := connectWithin(ctx, url)
	if err != nil {
		return err
	}
	defer nc.Close()
	js, err := jetstream.New(nc)
	if err != nil {
		return err
	}
	_, err = js.CreateOrUpdateStream(ctx, jetstream.StreamConfig{
		Name: eventStream, Subjects: []string{"correlia.v1.ev.>"},
		Duplicates: 10 * time.Minute,
	})
	if err != nil {
		return fmt.Errorf("create stream: %w", err)
	}
	return writeUntil(ctx, func() error {
		_, err := fmt.Println("stream " + eventStream)
		return err
	})
}

func sub(args []string) error {
	nc, _, err := connect(args, "sub")
	if err != nil {
		return err
	}
	defer nc.Close()
	subscription, err := nc.SubscribeSync("correlia.v1.ev.>")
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
		fmt.Printf("%s %s\n", msg.Subject, msg.Data)
	}
}
