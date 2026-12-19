package main

import (
	"context"
	"io"
	"net"
	"testing"
	"testing/synctest"
	"time"

	"github.com/nats-io/nats.go"
	"github.com/nats-io/nats.go/jetstream"
	pluginv1 "github.com/sh1ny/correlia/plugins/protocol/correlia/plugin/v1"
)

func TestConfigureDeadlines(t *testing.T) {
	for _, tc := range []struct {
		name                     string
		withDeadline, cancelDial bool
	}{
		{"call", true, false}, {"fallback", false, false}, {"cancel-dial", true, true}, {"cancel-lookup", false, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			synctest.Test(t, func(t *testing.T) {
				ctx, cancel := context.WithCancel(t.Context())
				defer cancel()
				now := time.Now()
				dialEnd, lookupEnd := now.Add(5*time.Second), now.Add(8*time.Second)
				if tc.withDeadline {
					dialEnd = now.Add(2 * time.Minute)
					lookupEnd = dialEnd
					var stop context.CancelFunc
					ctx, stop = context.WithDeadline(ctx, dialEnd)
					defer stop()
				}
				check := func(stage string, ctx context.Context, want time.Time) {
					if end, ok := ctx.Deadline(); !ok || !end.Equal(want) {
						t.Fatalf("%s deadline %v, want %v", stage, end, want)
					}
				}
				dialed, looked := false, false
				service := outputServices{
					dial: func(ctx context.Context, _ string, _ ...nats.Option) (*nats.Conn, error) {
						dialed = true
						check("dial", ctx, dialEnd)
						if tc.cancelDial {
							cancel()
							<-ctx.Done()
							return nil, ctx.Err()
						}
						return nil, nil
					},
					lookup: func(ctx context.Context, _ *nats.Conn, _ string) (jetstream.JetStream, *jetstream.StreamInfo, error) {
						looked = true
						check("lookup", ctx, lookupEnd)
						cancel()
						<-ctx.Done()
						return nil, nil, ctx.Err()
					},
				}
				response, err := service.Configure(ctx, &pluginv1.ConfigureRequest{ConfigJson: []byte(`{"server":"nats://127.0.0.1:4222","stream":"events"}`)})
				if !dialed || looked == tc.cancelDial || err != nil || response.Accepted || response.ErrorClass != "nats_unavailable" {
					t.Fatalf("dial %v lookup %v response %v err %v", dialed, looked, response, err)
				}
			})
		})
	}
}

// Fail the initial dial, then observe the deadline nats.go sets on reconnect.
type reconnectProbe struct {
	net.Conn
	first     bool
	handshake chan time.Duration
}

func (p *reconnectProbe) InProcessConn() (net.Conn, error) {
	if p.first {
		p.first = false
		return nil, io.EOF
	}
	return p, nil
}

func (p *reconnectProbe) SetDeadline(end time.Time) error {
	if !end.IsZero() {
		p.handshake <- time.Until(end)
	}
	return p.Conn.SetDeadline(end)
}

func TestReconnectHandshakeTimeout(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		client, peer := net.Pipe()
		defer client.Close()
		peer.Close() // End the handshake at the first read, not by timeout.
		probe := &reconnectProbe{Conn: client, first: true, handshake: make(chan time.Duration, 1)}
		ctx, cancel := context.WithTimeout(t.Context(), time.Minute)
		conn, err := dialNATS(ctx, nats.DefaultURL, nats.InProcessServer(probe),
			nats.RetryOnFailedConnect(true), nats.MaxReconnects(1))
		cancel()
		if err != nil {
			t.Fatal(err)
		}
		defer conn.Close()
		if got := <-probe.handshake; got != 5*time.Second {
			t.Fatalf("reconnect handshake budget = %v, want 5s", got)
		}
	})
}

func TestCanceledHandshakeClosesSocket(t *testing.T) {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	ctx, cancel := context.WithTimeout(t.Context(), 2*time.Minute)
	defer cancel()
	done := make(chan error, 1)
	go func() { conn, err := dialNATS(ctx, "nats://"+listener.Addr().String()); conn.Close(); done <- err }()
	stop := context.AfterFunc(ctx, func() { listener.Close() })
	defer stop()
	peer, err := listener.Accept()
	if err != nil {
		t.Fatal(err)
	}
	defer peer.Close()
	cancel()
	if err := <-done; err != context.Canceled {
		t.Fatalf("handshake: %v", err)
	}
}
