package main

import (
	"bufio"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/json"
	"encoding/pem"
	"errors"
	"io"
	"math/big"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"time"

	pluginv1 "github.com/sh1ny/correlia/plugins/protocol/correlia/plugin/v1"
)

func TestInvalidTLSRootIsRejectedBeforeDial(t *testing.T) {
	root := testCA(t)
	ca, leaf := root.pem(), root.leaf(t, net.IPv4(127, 0, 0, 1))
	otherBlock := pem.EncodeToMemory(&pem.Block{Type: "UNEXPECTED", Bytes: []byte("not a CA")})
	leafBlock := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: leaf.Certificate[0]})
	for _, tc := range []struct {
		name, scheme string
		root         any
	}{
		{"null", "tls", nil}, {"number", "tls", 1}, {"empty", "tls", ""},
		{"unparseable", "tls", "not a certificate"},
		{"valid_then_malformed", "tls", string(ca) + "-----BEGIN CERTIFICATE-----\nbroken\n"},
		{"valid_then_non_pem", "tls", string(ca) + "unexpected material"},
		{"valid_then_unexpected_pem", "tls", string(ca) + string(otherBlock)},
		{"valid_then_leaf", "tls", string(ca) + string(leafBlock)},
		{"plain_url", "nats", string(ca)},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ln := testTCPListener(t)
			request := configRequest(t, tc.scheme+"://"+ln.Addr().String(), true, tc.root)
			response, err := (&outputServices{}).Configure(context.Background(), request)
			checkTLS(t, err)
			fields := response.GetFieldErrors()
			if len(fields) != 1 || fields[0].GetField() != "tls_ca_pem" || response.GetAccepted() {
				t.Errorf("unexpected validation result: %v", response)
			}
			// Check the accept queue synchronously; do not infer no dial from a sleep.
			raw, err := ln.SyscallConn()
			checkTLS(t, err)
			var acceptErr error
			checkTLS(t, raw.Control(func(fd uintptr) {
				peer, _, err := syscall.Accept4(int(fd), syscall.SOCK_CLOEXEC|syscall.SOCK_NONBLOCK)
				acceptErr = err
				if err == nil {
					_ = syscall.Close(peer)
				}
			}))
			if !errors.Is(acceptErr, syscall.EAGAIN) {
				t.Fatalf("expected no TCP connection, got %v", acceptErr)
			}
		})
	}
}

func TestTLSRootSelectionOnActualConnection(t *testing.T) {
	if endpoint := os.Getenv("CORRELIA_NATS_TLS_TEST_URL"); endpoint != "" {
		root, configured := os.LookupEnv("CORRELIA_NATS_TLS_TEST_CA")
		request := configRequest(t, endpoint, configured, root)
		// The peer only proves whether CONNECT follows TLS, not JetStream setup.
		_, err := (&outputServices{}).Configure(context.Background(), request)
		checkTLS(t, err)
		return
	}

	rightIP := net.IPv4(127, 0, 0, 1)
	ambient, private := testCA(t), testCA(t)
	ambientCA, ambientPeer := ambient.pem(), ambient.leaf(t, rightIP)
	privateCA, privatePeer := private.pem(), private.leaf(t, rightIP)
	wrongName := private.leaf(t, net.IPv4(127, 0, 0, 2))
	ambientFile := filepath.Join(t.TempDir(), "ambient.pem")
	checkTLS(t, os.WriteFile(ambientFile, ambientCA, 0600))
	for _, tc := range []struct {
		name string
		cert tls.Certificate
		root []byte
		want bool
	}{
		{"private_root", privatePeer, privateCA, true},
		{"private_root_wrong_ip", wrongName, privateCA, false},
		{"ambient_root_when_omitted", ambientPeer, nil, true},
		{"ambient_root_excluded", ambientPeer, privateCA, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ln := testTCPListener(t)
			connected := make(chan bool, 1)
			go probeNATSConnect(ln, tc.cert, connected)
			ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
			defer cancel()
			cmd := exec.CommandContext(ctx, os.Args[0], "-test.run=^TestTLSRootSelectionOnActualConnection$")
			cmd.Env = append(os.Environ(), "SSL_CERT_FILE="+ambientFile, "SSL_CERT_DIR="+filepath.Dir(ambientFile),
				"CORRELIA_NATS_TLS_TEST_URL=tls://"+ln.Addr().String())
			if tc.root != nil {
				cmd.Env = append(cmd.Env, "CORRELIA_NATS_TLS_TEST_CA="+string(tc.root))
			}
			out, err := cmd.CombinedOutput()
			_ = ln.Close()
			if err != nil {
				t.Fatalf("client process: %v: %s", err, out)
			}
			select {
			case got := <-connected:
				if got != tc.want {
					t.Fatalf("peer received NATS CONNECT: %t, want %t", got, tc.want)
				}
			case <-ctx.Done():
				t.Fatal("connected-socket probe did not finish")
			}
		})
	}
}

func probeNATSConnect(ln *net.TCPListener, cert tls.Certificate, connected chan<- bool) {
	sent := false
	defer func() { connected <- sent }()
	socket, err := ln.AcceptTCP()
	if err != nil {
		return
	}
	defer socket.Close()
	_ = socket.SetDeadline(time.Now().Add(15 * time.Second))
	if _, err := io.WriteString(socket, "INFO {\"server_id\":\"probe\",\"tls_required\":true}\r\n"); err != nil {
		return
	}
	secure := tls.Server(socket, &tls.Config{Certificates: []tls.Certificate{cert}})
	line, err := bufio.NewReader(secure).ReadString('\n')
	sent = err == nil && strings.HasPrefix(line, "CONNECT ")
}

func configRequest(t *testing.T, address string, configured bool, root any) *pluginv1.ConfigureRequest {
	t.Helper()
	fields := map[string]any{"server": address, "stream": "CORRELIA_EVENTS"}
	if configured {
		fields["tls_ca_pem"] = root
	}
	encoded, err := json.Marshal(fields)
	checkTLS(t, err)
	return &pluginv1.ConfigureRequest{ConfigJson: encoded}
}

func testTCPListener(t *testing.T) *net.TCPListener {
	t.Helper()
	ln, err := net.ListenTCP("tcp4", &net.TCPAddr{IP: net.IPv4(127, 0, 0, 1)})
	checkTLS(t, err)
	t.Cleanup(func() { _ = ln.Close() })
	return ln
}

type testIssuer struct {
	cert *x509.Certificate
	key  ed25519.PrivateKey
}

func testCA(t *testing.T) testIssuer {
	t.Helper()
	pub, key, err := ed25519.GenerateKey(rand.Reader)
	checkTLS(t, err)
	now := time.Now()
	ca := &x509.Certificate{SerialNumber: big.NewInt(1), Subject: pkix.Name{CommonName: "NATS test CA"},
		NotBefore: now.Add(-time.Hour), NotAfter: now.Add(time.Hour), BasicConstraintsValid: true, IsCA: true,
		KeyUsage: x509.KeyUsageCertSign}
	der, err := x509.CreateCertificate(rand.Reader, ca, ca, pub, key)
	checkTLS(t, err)
	root, err := x509.ParseCertificate(der)
	checkTLS(t, err)
	return testIssuer{root, key}
}

func (i testIssuer) pem() []byte {
	return pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: i.cert.Raw})
}

func (i testIssuer) leaf(t *testing.T, ip net.IP) tls.Certificate {
	t.Helper()
	pub, key, err := ed25519.GenerateKey(rand.Reader)
	checkTLS(t, err)
	leaf := &x509.Certificate{SerialNumber: big.NewInt(2), NotBefore: i.cert.NotBefore, NotAfter: i.cert.NotAfter,
		IPAddresses: []net.IP{ip}, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth}}
	der, err := x509.CreateCertificate(rand.Reader, leaf, i.cert, pub, i.key)
	checkTLS(t, err)
	return tls.Certificate{Certificate: [][]byte{der, i.cert.Raw}, PrivateKey: key}
}

func checkTLS(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}
