package main

import (
	"fmt"
	"io"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"testing"
	"time"

	"github.com/nats-io/nats-server/v2/server"
	"github.com/nats-io/nats.go"
)

// TestNatsDevTopologyFixture is launched by the Dart plugin regression. An
// ordinary cluster route advertises the test's alternate listener. Nothing in
// the production command can enable this fixture.
func TestNatsDevTopologyFixture(t *testing.T) {
	alternate := os.Getenv("CORRELIA_NATSDEV_TEST_ALTERNATE")
	if alternate == "" {
		return
	}
	port, err := strconv.Atoi(os.Getenv("CORRELIA_NATSDEV_TEST_PORT"))
	must(t, err)
	dir := os.Getenv("CORRELIA_NATSDEV_TEST_ROOT")
	ca := filepath.Join(dir, "root.pem")
	config, err := demoTLS(ca)
	must(t, err)
	cluster := server.ClusterOpts{Name: "test-dial-observation", Host: "127.0.0.1", Port: server.RANDOM_PORT}
	seed := startTopologyNode(t, &server.Options{
		Host: "127.0.0.1", Port: server.RANDOM_PORT, ServerName: "alternate-advertiser",
		ClientAdvertise: alternate, Cluster: cluster, NoSigs: true, TLSConfig: config.Clone(),
	})
	route := &url.URL{Scheme: "nats-route", Host: seed.ClusterAddr().String()}
	store := filepath.Join(dir, "store")
	must(t, os.Mkdir(store, 0700))
	entry := startTopologyNode(t, &server.Options{
		Host: "127.0.0.1", Port: port, ServerName: "configured-endpoint",
		Cluster: cluster, NoSigs: true, Routes: []*url.URL{route}, TLSConfig: config,
		LogFile: filepath.Join(store, "nats.log"),
	})
	address := "tls://" + entry.Addr().String()
	updated := make(chan struct{}, 1)
	probe, err := nats.Connect(address, nats.RootCAs(ca), nats.NoReconnect(), nats.DiscoveredServersHandler(func(*nats.Conn) {
		select {
		case updated <- struct{}{}:
		default:
		}
	}))
	must(t, err)
	defer probe.Close()
	deadline := time.NewTimer(45 * time.Second)
	defer deadline.Stop()
	for !hasAnnouncedEndpoint(t, probe, alternate) {
		select {
		case <-updated:
		case <-deadline.C:
			t.Fatalf("test topology did not advertise %s to an ordinary client", alternate)
		}
	}
	fmt.Println("ready", address)
	_, err = io.Copy(io.Discard, os.Stdin)
	must(t, err)
}

func startTopologyNode(t *testing.T, opts *server.Options) *server.Server {
	t.Helper()
	peer, err := server.NewServer(opts)
	must(t, err)
	if opts.LogFile != "" {
		peer.ConfigureLogger()
	}
	go peer.Start()
	t.Cleanup(func() { peer.Shutdown(); peer.WaitForShutdown() })
	if !peer.ReadyForConnections(30 * time.Second) {
		t.Fatal("test cluster node did not start")
	}
	return peer
}

func hasAnnouncedEndpoint(t *testing.T, probe *nats.Conn, alternate string) bool {
	t.Helper()
	for _, server := range probe.DiscoveredServers() {
		u, err := url.Parse(server)
		must(t, err)
		if u.Host == alternate {
			return true
		}
	}
	return false
}
