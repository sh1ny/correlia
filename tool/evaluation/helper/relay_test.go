package main

import (
	"context"
	"io"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestRelayPreservesHalfClose(t *testing.T) {
	upstream, err := net.ListenTCP("tcp4", &net.TCPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer upstream.Close()
	clientSide, err := net.ListenTCP("tcp4", &net.TCPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer clientSide.Close()
	server := make(chan error, 1)
	go func() {
		connection, err := upstream.AcceptTCP()
		if err != nil {
			server <- err
			return
		}
		defer connection.Close()
		request, err := io.ReadAll(connection)
		if err == nil {
			_, err = connection.Write(append([]byte("answer:"), request...))
		}
		server <- err
	}()
	client, err := net.DialTCP("tcp4", nil, clientSide.Addr().(*net.TCPAddr))
	if err != nil {
		t.Fatal(err)
	}
	defer client.Close()
	peer, err := clientSide.AcceptTCP()
	if err != nil {
		t.Fatal(err)
	}
	defer peer.Close()
	result := make(chan error, 1)
	go func() { result <- bridge(context.Background(), peer, "tcp4", upstream.Addr().String()) }()
	if _, err := io.WriteString(client, "half-closed request"); err != nil {
		t.Fatal(err)
	}
	if err := client.CloseWrite(); err != nil {
		t.Fatal(err)
	}
	answer, err := io.ReadAll(client)
	if err != nil || string(answer) != "answer:half-closed request" {
		t.Fatalf("reply = %q, err = %v", answer, err)
	}
	if err := <-result; err != nil {
		t.Fatal(err)
	}
	if err := <-server; err != nil {
		t.Fatal(err)
	}
}

func TestInsideRelayTakesOnlyUnownedStaleSockets(t *testing.T) {
	root := t.TempDir()
	path := filepath.Join(root, filepath.Base(routes[0].socket))
	listener, err := net.ListenUnix("unix", &net.UnixAddr{Name: path, Net: "unix"})
	if err != nil {
		t.Fatal(err)
	}
	listener.SetUnlinkOnClose(false)
	if err := listener.Close(); err != nil {
		t.Fatal(err)
	}
	owner, err := lockSockets(root)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { owner.Close() })
	if _, err := os.Lstat(path); !os.IsNotExist(err) {
		t.Fatalf("stale socket was not removed: %v", err)
	}
	if err := os.WriteFile(path, []byte("keep me"), 0600); err != nil {
		t.Fatal(err)
	}
	if second, err := lockSockets(root); err == nil {
		second.Close()
		t.Fatal("second owner acquired the active volume")
	}
	if err := owner.Close(); err != nil {
		t.Fatal(err)
	}
	if another, err := lockSockets(root); err == nil || !strings.Contains(err.Error(), "non-socket path") {
		if another != nil {
			another.Close()
		}
		t.Fatalf("unexpected result for a regular file: %v", err)
	}
	if bytes, err := os.ReadFile(path); err != nil || string(bytes) != "keep me" {
		t.Fatalf("stock relay path was modified: %q, %v", bytes, err)
	}
}

func TestSecondBindFailureClosesTheFirstListener(t *testing.T) {
	occupied, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer occupied.Close()
	firstAddress := t.TempDir() + "/first.sock"
	listeners, err := bindMappings([]mapping{
		{network: "unix", address: firstAddress},
		{network: "tcp4", address: occupied.Addr().String()},
	})
	if err == nil {
		for _, listener := range listeners {
			listener.Close()
		}
		t.Fatal("second bind should have failed")
	}
	if !strings.Contains(err.Error(), occupied.Addr().String()) {
		t.Fatalf("bind error did not name the occupied address: %v", err)
	}
	listener, err := net.Listen("unix", firstAddress)
	if err != nil {
		t.Fatalf("first address stayed occupied: %v", err)
	}
	listener.Close()
}

func TestRelaysForwardTheInboxButCheckOnlyApiAndWeb(t *testing.T) {
	forwarded := map[string]bool{}
	checked := map[string]bool{}
	for _, route := range routes {
		forwarded[route.address] = true
		if route.path != "" {
			checked[route.address] = true
		}
	}
	for _, address := range []string{"127.0.0.1:18080", "127.0.0.1:18082", "127.0.0.1:18025"} {
		if !forwarded[address] {
			t.Fatalf("no route for %s", address)
		}
	}
	if len(checked) != 2 || !checked["127.0.0.1:18080"] || !checked["127.0.0.1:18082"] {
		t.Fatalf("health covers %v, not only the API and web routes", checked)
	}
}
