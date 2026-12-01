package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"math"
	"net"
	"time"

	"github.com/nats-io/nats.go"
	"github.com/nats-io/nats.go/jetstream"
)

const eventStream = "CORRELIA_EVENTS"
const consumeLimit = 30 * time.Second

// consume owns diagnostics as well as output. main must not print its errors
// synchronously: both output destinations may be full when the budget ends.
func consume(args []string, out, diagnostics io.Writer) int {
	started := time.Now()
	flags := flag.NewFlagSet("consume", flag.ContinueOnError)
	flags.SetOutput(io.Discard)
	url := flags.String("url", "", "NATS server URL")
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
	if err := consumeStream(ctx, *url, explicit, *count, out, *sequence); err != nil {
		return consumeFailure(deadline, diagnostics, err)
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

func consumeStream(ctx context.Context, url string, explicit bool, count uint64, out io.Writer, sequence bool) error {
	nc, err := connectWithin(ctx, url)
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
	var first uint64
	ceiling := uint64(math.MaxUint64)
	if !explicit {
		state := stream.CachedInfo().State
		first, ceiling, count = state.FirstSeq, state.LastSeq, state.Msgs
	}
	emitted, err := readOrdered(ctx, stream, first, ceiling, count, out, sequence)
	if err != nil {
		return fmt.Errorf("consume: %d of %d rows: %w", emitted, count, err)
	}
	return nil
}

// A ceiling bounds sequences, not a row count. The final captured sequence
// may already have been deleted, and a later publish cannot fill a lost row.
func readOrdered(ctx context.Context, stream jetstream.Stream, first, ceiling, count uint64, out io.Writer, sequence bool) (uint64, error) {
	if count == 0 {
		return 0, nil
	}
	config := jetstream.OrderedConsumerConfig{}
	if first != 0 {
		config.DeliverPolicy, config.OptStartSeq = jetstream.DeliverByStartSequencePolicy, first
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
	var previous uint64
	for emitted := uint64(0); emitted < count; emitted++ {
		msg, err := messages.Next(jetstream.NextContext(ctx))
		if err != nil {
			return emitted, err
		}
		meta, err := msg.Metadata()
		if err != nil {
			return emitted, err
		}
		seq := meta.Sequence.Stream
		if seq < first || seq <= previous || seq > ceiling {
			return emitted, fmt.Errorf("unexpected retained sequence %d after %d (maximum %d)", seq, previous, ceiling)
		}
		if err := writeUntil(ctx, func() error {
			if sequence {
				_, err := fmt.Fprintf(out, "%d %s %s\n", seq, msg.Subject(), msg.Data())
				return err
			}
			_, err := fmt.Fprintf(out, "%s %s\n", msg.Subject(), msg.Data())
			return err
		}); err != nil {
			return emitted, err
		}
		previous = seq
	}
	return count, nil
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

func connectWithin(ctx context.Context, url string) (*nats.Conn, error) {
	deadline, _ := ctx.Deadline()
	nc, err := nats.Connect(url, nats.Timeout(time.Until(deadline)), nats.NoReconnect(), nats.SetCustomDialer(leaseDialer{ctx}))
	if err != nil {
		return nil, fmt.Errorf("connect: %w", err)
	}
	return nc, nil
}
