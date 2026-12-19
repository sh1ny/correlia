package main

import (
	"context"
	"net"
	"sync"
	"time"

	"github.com/nats-io/nats.go"
)

// A connection can outlive Configure. Only the initial DNS lookup, TCP dial
// and handshake belong to its context. Reconnects use their own timeout.
type configureDialer struct {
	mu      sync.Mutex
	initial context.Context
	stop    func() bool
}

func (d *configureDialer) Dial(network, address string) (net.Conn, error) {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.initial == nil {
		return net.DialTimeout(network, address, 5*time.Second)
	}
	conn, err := (&net.Dialer{}).DialContext(d.initial, network, address)
	if err == nil {
		d.stop = context.AfterFunc(d.initial, func() { conn.Close() })
	}
	return conn, err
}

func dialNATS(ctx context.Context, server string, options ...nats.Option) (*nats.Conn, error) {
	d := &configureDialer{initial: ctx}
	end, _ := ctx.Deadline()
	options = append(options, nats.SkipHostLookup(), nats.SetCustomDialer(d), nats.Timeout(time.Until(end)))
	conn, err := nats.Connect(server, options...)
	d.mu.Lock()
	d.initial = nil
	if d.stop != nil {
		d.stop()
		d.stop = nil
	}
	d.mu.Unlock()
	if ctx.Err() != nil {
		conn.Close()
		return nil, ctx.Err()
	}
	return conn, err
}
