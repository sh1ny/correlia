package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"sync"
	"syscall"
	"time"

	"golang.org/x/sys/unix"
)

const socketRoot = "/run/correlia-relay"

// routes are the forwarded listeners. A route with a health path is part of
// the relays' health check; the inbox has none, so a stopped mail catcher
// never makes a relay unhealthy.
var routes = [...]struct{ address, socket, path string }{
	{"127.0.0.1:18080", filepath.Join(socketRoot, "api.sock"), "/startupz"},
	{"127.0.0.1:18082", filepath.Join(socketRoot, "web.sock"), "/incidents"},
	{"127.0.0.1:18025", filepath.Join(socketRoot, "inbox.sock"), ""},
}

type mapping struct {
	network, address   string
	destinationNetwork string
	destination        string
}

func bindMappings(mappings []mapping) ([]net.Listener, error) {
	listeners := make([]net.Listener, 0, len(mappings))
	for _, route := range mappings {
		listener, err := net.Listen(route.network, route.address)
		if err != nil {
			for _, opened := range listeners {
				opened.Close()
			}
			return nil, fmt.Errorf("relay cannot bind %s: %w", route.address, err)
		}
		listeners = append(listeners, listener)
	}
	return listeners, nil
}

func lockSockets(root string) (*os.File, error) {
	file, err := os.Open(root)
	if err != nil {
		return nil, err
	}
	if err := unix.Flock(int(file.Fd()), unix.LOCK_EX|unix.LOCK_NB); err != nil {
		file.Close()
		return nil, errors.New("another inside relay owns the socket volume")
	}
	for _, route := range routes {
		path := filepath.Join(root, filepath.Base(route.socket))
		info, err := os.Lstat(path)
		switch {
		case errors.Is(err, os.ErrNotExist):
		case err != nil || info.Mode()&os.ModeSocket == 0:
			file.Close()
			return nil, fmt.Errorf("refusing to replace non-socket path %s", path)
		default:
			if err := os.Remove(path); err != nil {
				file.Close()
				return nil, err
			}
		}
	}
	return file, nil
}

func relay(inside bool) error {
	ctx, cancel := signal.NotifyContext(context.Background(), syscall.SIGTERM, syscall.SIGINT)
	defer cancel()
	mappings := make([]mapping, 0, len(routes))
	if inside {
		lock, err := lockSockets(socketRoot)
		if err != nil {
			return err
		}
		defer lock.Close()
		unix.Umask(0077)
	}
	for _, route := range routes {
		if inside {
			mappings = append(mappings, mapping{"unix", route.socket, "tcp4", route.address})
		} else {
			mappings = append(mappings, mapping{"tcp4", route.address, "unix", route.socket})
		}
	}
	listeners, err := bindMappings(mappings)
	if err != nil {
		return err
	}
	defer func() {
		for _, listener := range listeners {
			listener.Close()
		}
	}()

	permits := make(chan struct{}, 64)
	failed := make(chan error, len(listeners))
	var acceptors, clients sync.WaitGroup
	for i, listener := range listeners {
		route := mappings[i]
		acceptors.Go(func() {
			for {
				client, err := listener.Accept()
				if err != nil {
					failed <- err
					return
				}
				select {
				case permits <- struct{}{}:
					clients.Go(func() {
						defer func() { <-permits }()
						defer client.Close()
						_ = bridge(ctx, client, route.destinationNetwork, route.destination)
					})
				default:
					client.Close()
				}
			}
		})
	}
	select {
	case <-ctx.Done():
	case err = <-failed:
		cancel()
	}
	for _, listener := range listeners {
		listener.Close()
	}
	acceptors.Wait()
	clients.Wait()
	return err
}

func bridge(ctx context.Context, client net.Conn, network, destination string) error {
	dial := net.Dialer{Timeout: 5 * time.Second}
	upstream, err := dial.DialContext(ctx, network, destination)
	if err != nil {
		return err
	}
	defer upstream.Close()
	closeBoth := func() {
		client.Close()
		upstream.Close()
	}
	stop := context.AfterFunc(ctx, closeBoth)
	defer stop()
	type halfCloser interface {
		CloseWrite() error
	}
	copyHalf := func(destination, source net.Conn) error {
		if _, err := io.Copy(destination, source); err != nil {
			closeBoth()
			return err
		}
		if err := destination.(halfCloser).CloseWrite(); err != nil {
			closeBoth()
			return err
		}
		return nil
	}
	copied := make(chan error, 1)
	go func() { copied <- copyHalf(upstream, client) }()
	replyErr := copyHalf(client, upstream)
	return errors.Join(replyErr, <-copied)
}

func healthy(useSocket bool) error {
	for _, route := range routes {
		if route.path == "" {
			continue
		}
		dialer := net.Dialer{Timeout: 3 * time.Second}
		transport := &http.Transport{
			DisableKeepAlives: true,
			DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
				if useSocket {
					return dialer.DialContext(ctx, "unix", route.socket)
				}
				return dialer.DialContext(ctx, "tcp4", route.address)
			},
		}
		client := http.Client{
			Transport:     transport,
			Timeout:       4 * time.Second,
			CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
		}
		response, err := client.Get("http://" + route.address + route.path)
		if err != nil {
			return fmt.Errorf("%s%s is not ready", route.address, route.path)
		}
		response.Body.Close()
		if response.StatusCode != http.StatusOK {
			return fmt.Errorf("%s%s returned %d", route.address, route.path, response.StatusCode)
		}
	}
	return nil
}
