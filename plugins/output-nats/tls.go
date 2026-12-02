package main

import (
	"bytes"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"encoding/pem"
	"net/url"
)

func privateNATSTLS(value json.RawMessage, address *url.URL) *tls.Config {
	var bundle string
	if address.Scheme != "tls" || json.Unmarshal(value, &bundle) != nil {
		return nil
	}
	roots := x509.NewCertPool()
	input := bytes.TrimSpace([]byte(bundle))
	if len(input) == 0 {
		return nil
	}
	begin := []byte("-----BEGIN CERTIFICATE-----")
	end := []byte("-----END CERTIFICATE-----")
	for len(input) != 0 {
		if !bytes.HasPrefix(input, begin) {
			return nil
		}
		body, remainder, found := bytes.Cut(input[len(begin):], end)
		// pem.Decode alone can skip invalid blocks and resume at a later BEGIN.
		if !found || bytes.Contains(body, []byte("-----BEGIN ")) {
			return nil
		}
		block, extra := pem.Decode(input[:len(begin)+len(body)+len(end)])
		if block == nil || len(block.Headers) != 0 || len(extra) != 0 {
			return nil
		}
		cert, err := x509.ParseCertificate(block.Bytes)
		if err != nil || !cert.IsCA {
			return nil
		}
		input = bytes.TrimSpace(remainder)
		if len(input) == len(remainder) && len(input) != 0 {
			return nil // No whitespace separates this end marker from the next block.
		}
		roots.AddCert(cert)
	}
	return &tls.Config{RootCAs: roots, ServerName: address.Hostname(), MinVersion: tls.VersionTLS12}
}
