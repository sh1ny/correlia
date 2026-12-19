package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"math"
	"net"
	neturl "net/url"
	"strings"
	"time"

	"github.com/nats-io/nats.go"
	"github.com/nats-io/nats.go/jetstream"
)

const eventStream = "CORRELIA_EVENTS"
const consumeLimit = 30 * time.Second

// consume owns diagnostics as well as output. main must not print its errors
// synchronously: both output destinations may be full when the budget ends.
func consume(args []string, out, diagnostics io.Writer) int {
	return consumeWithRead(args, out, diagnostics, consumeStream)
}

func consumeWithRead(args []string, out, diagnostics io.Writer,
	read func(context.Context, string, string, bool, uint64, io.Writer, bool) error,
) int {
	started := time.Now()
	flags := flag.NewFlagSet("consume", flag.ContinueOnError)
	flags.SetOutput(io.Discard)
	url := flags.String("url", "", "NATS server URL")
	caFile := flags.String("tls-ca", "", "public CA file for this TLS server")
	count := flags.Uint64("count", 0, "requested message count (default: retained snapshot)")
	timeout := flags.Duration("deadline", consumeLimit, "deadline, at most 30s")
	sequence := flags.Bool("with-sequence", false, "prefix rows with the JetStream sequence")
	err := flags.Parse(args)
	if err == nil && (*url == "" || flags.NArg() != 0 || *timeout <= 0 || *timeout > consumeLimit) {
		err = errors.New("consume requires --url and a positive --deadline no greater than 30s")
	}
	if err != nil {
		return consumeFailure(started.Add(100*time.Millisecond), diagnostics, err)
	}
	explicit := false
	flags.Visit(func(f *flag.Flag) { explicit = explicit || f.Name == "count" })
	deadline := started.Add(*timeout)
	reserve := min(100*time.Millisecond, *timeout/10)
	ctx, cancel := context.WithDeadline(context.Background(), deadline.Add(-reserve))
	defer cancel()
	// The ordered client's internal reset may outlast NextContext. Keep the
	// process's deadline even if that reset cannot return to this caller.
	result := make(chan error, 1)
	go func() { result <- read(ctx, *url, *caFile, explicit, *count, out, *sequence) }()
	hardStop := time.NewTimer(time.Until(deadline.Add(-reserve / 2)))
	defer hardStop.Stop()
	select {
	case err := <-result:
		if err != nil {
			return consumeFailure(deadline, diagnostics, err)
		}
	case <-hardStop.C:
		return consumeFailure(deadline, diagnostics, errors.New("consume: deadline before completing retained read"))
	}
	return 0
}

func consumeFailure(deadline time.Time, diagnostics io.Writer, cause error) int {
	ctx, cancel := context.WithDeadline(context.Background(), deadline)
	defer cancel()
	_ = writeUntil(ctx, func() error {
		_, err := fmt.Fprintln(diagnostics, cause)
		return err
	})
	return 1
}

func consumeStream(ctx context.Context, url, caFile string, explicit bool, count uint64, out io.Writer, sequence bool) error {
	nc, err := connectWithin(ctx, url, caFile)
	if err != nil {
		return err
	}
	defer nc.Close()
	js, err := jetstream.New(nc)
	if err != nil {
		return err
	}
	stream, err := js.Stream(ctx, eventStream)
	if err != nil {
		return fmt.Errorf("look up %s: %w", eventStream, err)
	}
	window := readWindow{ceiling: math.MaxUint64, count: count}
	if !explicit {
		window = retainedWindow(stream.CachedInfo())
	}
	emitted, err := readOrdered(ctx, stream, window, out, sequence)
	if err != nil {
		return fmt.Errorf("consume: %d of %d rows: %w", emitted, window.count, err)
	}
	return nil
}

type readWindow struct {
	first, ceiling, count uint64
	retained              bool
	created               time.Time
}

func retainedWindow(info *jetstream.StreamInfo) readWindow {
	return readWindow{
		first: info.State.FirstSeq, ceiling: info.State.LastSeq, count: info.State.Msgs,
		retained: true, created: info.Created,
	}
}

func (w readWindow) checkGeneration(ctx context.Context, stream jetstream.Stream) error {
	if !w.retained {
		return nil
	}
	info, err := stream.Info(ctx)
	if err != nil {
		return fmt.Errorf("stream generation unavailable: %w", err)
	}
	if info.Created.IsZero() {
		return errors.New("stream generation missing")
	}
	if !info.Created.Equal(w.created) {
		return errors.New("stream generation changed")
	}
	return nil
}

// A ceiling bounds sequences, not a row count. The final captured sequence
// may already have been deleted, and a later publish cannot fill a lost row.
func readOrdered(ctx context.Context, stream jetstream.Stream, w readWindow, out io.Writer, sequence bool) (uint64, error) {
	if w.count == 0 {
		return 0, nil
	}
	if w.retained && w.created.IsZero() {
		return 0, errors.New("captured stream generation missing")
	}
	config := jetstream.OrderedConsumerConfig{}
	if w.first != 0 {
		config.DeliverPolicy, config.OptStartSeq = jetstream.DeliverByStartSequencePolicy, w.first
	}
	consumer, err := stream.OrderedConsumer(ctx, config)
	if err != nil {
		return 0, fmt.Errorf("ordered consumer: %w", err)
	}
	messages, err := consumer.Messages(jetstream.PullMaxMessages(1))
	if err != nil {
		return 0, err
	}
	defer messages.Stop()
	if err := w.checkGeneration(ctx, stream); err != nil {
		return 0, fmt.Errorf("%w after setup", err)
	}
	var previous uint64
	for emitted := uint64(0); emitted < w.count; emitted++ {
		msg, err := messages.Next(jetstream.NextContext(ctx))
		if err != nil {
			return emitted, err
		}
		meta, err := msg.Metadata()
		if err != nil {
			return emitted, err
		}
		seq := meta.Sequence.Stream
		if seq < w.first || seq <= previous || seq > w.ceiling {
			return emitted, fmt.Errorf("unexpected retained sequence %d after %d (maximum %d)", seq, previous, w.ceiling)
		}
		if err := w.checkGeneration(ctx, stream); err != nil {
			return emitted, fmt.Errorf("%w before row %d", err, seq)
		}
		if err := writeRow(ctx, out, sequence, seq, msg.Subject(), msg.Data()); err != nil {
			return emitted, err
		}
		previous = seq
	}
	return w.count, w.checkGeneration(ctx, stream)
}

func writeRow(ctx context.Context, out io.Writer, sequence bool, seq uint64, subject string, data []byte) error {
	return writeUntil(ctx, func() error {
		if sequence {
			_, err := fmt.Fprintf(out, "%d %s %s\n", seq, subject, data)
			return err
		}
		_, err := fmt.Fprintf(out, "%s %s\n", subject, data)
		return err
	})
}

// There is at most one outstanding write per destination. A stalled pipe can
// leave the writer running, but it cannot keep the command process alive.
func writeUntil(ctx context.Context, write func() error) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	done := make(chan error, 1)
	go func() { done <- write() }()
	select {
	case <-ctx.Done():
		return ctx.Err()
	case err := <-done:
		if err != nil {
			return err
		}
		return ctx.Err()
	}
}

// nats.Connect reads INFO and performs negotiation after Dial returns. Closing
// the still-owned connection on cancellation covers both that period and I/O.
type leaseDialer struct{ ctx context.Context }

func (d leaseDialer) Dial(network, address string) (net.Conn, error) {
	dialer := net.Dialer{}
	conn, err := dialer.DialContext(d.ctx, network, address)
	if err != nil {
		return nil, err
	}
	return &leasedConnection{
		Conn: conn,
		stop: context.AfterFunc(d.ctx, func() { _ = conn.Close() }),
	}, nil
}

type leasedConnection struct {
	net.Conn
	stop func() bool
}

func (c *leasedConnection) Close() error {
	c.stop()
	return c.Conn.Close()
}

func connectWithin(ctx context.Context, url, caFile string, options ...nats.Option) (*nats.Conn, error) {
	deadline, _ := ctx.Deadline()
	return connectNats(url, caFile, append(options, nats.Timeout(time.Until(deadline)), nats.SetCustomDialer(leaseDialer{ctx}))...)
}

func connectNats(url, caFile string, options ...nats.Option) (*nats.Conn, error) {
	options = append(options, nats.NoReconnect())
	if caFile != "" {
		address, err := neturl.Parse(url)
		if err != nil || address.Scheme != "tls" || address.Hostname() == "" || strings.Contains(url, ",") {
			return nil, errors.New("--tls-ca requires one tls:// URL")
		}
		options = append(options, nats.RootCAs(caFile), nats.IgnoreDiscoveredServers())
	}
	nc, err := nats.Connect(url, options...)
	if err != nil {
		return nil, fmt.Errorf("connect: %w", err)
	}
	return nc, nil
}
