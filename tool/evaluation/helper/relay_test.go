package main

import (
	"context"
	"io"
	"net"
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
