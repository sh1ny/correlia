package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/nats-io/nats.go"
	"github.com/nats-io/nats.go/jetstream"
	pluginv1 "github.com/sh1ny/correlia/plugins/protocol/correlia/plugin/v1"
)

const subjectPrefix = "correlia.v1.ev.>"

type natsConfig struct {
	Server           string          `json:"server"`
	Stream           string          `json:"stream"`
	TLSCAPEM         json.RawMessage `json:"tls_ca_pem"`
	IncidentSubjects bool            `json:"incident_subjects"`
}

func (*outputServices) GetMetadata(context.Context, *pluginv1.GetMetadataRequest) (*pluginv1.GetMetadataResponse, error) {
	return &pluginv1.GetMetadataResponse{
		Name: "output-nats", Version: version, Kinds: []string{"output"},
		ConfigSchemaJson: []byte(`{"type":"object","additionalProperties":false,"required":["server","stream"],"properties":{"server":{"type":"string"},"stream":{"type":"string"},"tls_ca_pem":{"type":"string"},"incident_subjects":{"type":"boolean"}}}`),
	}, nil
}

func rejected(field, class string) *pluginv1.ConfigureResponse {
	return &pluginv1.ConfigureResponse{ErrorClass: class, FieldErrors: []*pluginv1.FieldError{{Field: field, Message: class}}}
}

// A literal in any variable position only covers part of the family.
// A trailing > must match at least one token.
func capturesAllSubjects(filter, family string, variables int) bool {
	parts := strings.Split(filter, ".")
	prefix := [...]string{"correlia", "v1", family}
	width := len(prefix) + variables
	for i, part := range parts {
		if part == ">" {
			return i == len(parts)-1 && i < width
		}
		if part != "*" && (i >= len(prefix) || part != prefix[i]) {
			return false
		}
	}
	return len(parts) == width
}

func setupContext(ctx context.Context, fallback time.Duration) (context.Context, context.CancelFunc) {
	if _, ok := ctx.Deadline(); ok {
		return context.WithCancel(ctx)
	}
	return context.WithTimeout(ctx, fallback)
}

func lookupStream(ctx context.Context, conn *nats.Conn, expected string) (jetstream.JetStream, *jetstream.StreamInfo, error) {
	js, err := jetstream.New(conn, jetstream.WithPublishAsyncMaxPending(64), jetstream.WithPublishAsyncTimeout(10*time.Second))
	if err != nil {
		return nil, nil, err
	}
	name, err := js.StreamNameBySubject(ctx, subjectPrefix)
	if err != nil {
		return nil, nil, err
	}
	if name != expected {
		return nil, nil, jetstream.ErrStreamNotFound
	}
	stream, err := js.Stream(ctx, name)
	if err != nil {
		return nil, nil, err
	}
	return js, stream.CachedInfo(), nil
}

// Configure uses the caller's deadline for both dial and stream lookup.
// Conformance exercises the shipped code, with no test-only timeout settings.
func (s *outputServices) Configure(ctx context.Context, req *pluginv1.ConfigureRequest) (*pluginv1.ConfigureResponse, error) {
	var config natsConfig
	decoder := json.NewDecoder(bytes.NewReader(req.GetConfigJson()))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&config) != nil {
		return rejected("server", "invalid_config"), nil
	}
	var trailing any
	if decoder.Decode(&trailing) != io.EOF {
		return rejected("server", "invalid_config"), nil
	}
	u, err := url.Parse(config.Server)
	if err != nil || u == nil || (u.Scheme != "nats" && u.Scheme != "tls") || u.Hostname() == "" || u.User != nil || u.RawQuery != "" || u.Fragment != "" || (u.Path != "" && u.Path != "/") || strings.Contains(config.Server, ",") {
		return rejected("server", "invalid_config"), nil
	}
	if config.Stream == "" || len(config.Stream) > 256 {
		return rejected("stream", "invalid_config"), nil
	}
	secrets := req.GetSecrets()
	for name, value := range secrets {
		if (name != "token" && name != "creds") || len(value) == 0 {
			return rejected(name, "invalid_secret"), nil
		}
	}
	if len(secrets["token"]) > 0 && len(secrets["creds"]) > 0 {
		return rejected("token", "invalid_secret"), nil
	}
	options := []nats.Option{
		nats.MaxReconnects(-1),
		nats.ErrorHandler(func(*nats.Conn, *nats.Subscription, error) {}),
	}
	if config.TLSCAPEM != nil {
		trust := privateNATSTLS(config.TLSCAPEM, u)
		if trust == nil {
			return rejected("tls_ca_pem", "invalid_config"), nil
		}
		options = append(options, nats.Secure(trust), nats.IgnoreDiscoveredServers())
	}
	if token := secrets["token"]; len(token) > 0 {
		options = append(options, nats.Token(string(token)))
	}
	if creds := secrets["creds"]; len(creds) > 0 {
		options = append(options, nats.UserCredentialBytes(creds))
	}
	dial := s.dial
	if dial == nil {
		dial = dialNATS
	}
	dialCtx, endDial := setupContext(ctx, 5*time.Second)
	conn, err := dial(dialCtx, config.Server, options...)
	endDial()
	if err != nil {
		if errors.Is(err, nats.ErrAuthorization) || errors.Is(err, nats.ErrAuthExpired) || errors.Is(err, nats.ErrAuthRevoked) {
			return rejected("server", "nats_auth_failed"), nil
		}
		return rejected("server", "nats_unavailable"), nil
	}
	lookup := s.lookup
	if lookup == nil {
		lookup = lookupStream
	}
	lookupCtx, endLookup := setupContext(ctx, 8*time.Second)
	js, info, err := lookup(lookupCtx, conn, config.Stream)
	endLookup()
	if err != nil {
		conn.Close()
		if errors.Is(err, jetstream.ErrStreamNotFound) {
			return rejected("stream", "stream_missing"), nil
		}
		return rejected("server", "nats_unavailable"), nil
	}
	events, incidents := false, false
	for _, filter := range info.Config.Subjects {
		events = events || capturesAllSubjects(filter, "ev", 4)
		incidents = incidents || capturesAllSubjects(filter, "incident", 2)
	}
	if !events || (config.IncidentSubjects && !incidents) {
		conn.Close()
		return rejected("stream", "stream_missing"), nil
	}
	s.mu.Lock()
	old := s.conn
	s.conn, s.js, s.stream = conn, js, config.Stream
	s.incidents = config.IncidentSubjects
	s.mu.Unlock()
	if old != nil {
		old.Close()
	}
	return &pluginv1.ConfigureResponse{
		Accepted:          true,
		Limits:            &pluginv1.DeliveryLimits{MaxEventsPerBatch: 64, MaxBytesPerBatch: 1048576, MaxOutstandingBatches: 1},
		ConfigurationInfo: map[string]string{"stream": config.Stream, "duplicate_window_ms": strconv.FormatInt(info.Config.Duplicates.Milliseconds(), 10)},
	}, nil
}

func (s *outputServices) CheckHealth(context.Context, *pluginv1.CheckHealthRequest) (*pluginv1.CheckHealthResponse, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	if s.conn == nil || !s.conn.IsConnected() {
		return &pluginv1.CheckHealthResponse{Reason: "nats_unavailable"}, nil
	}
	return &pluginv1.CheckHealthResponse{Serving: true}, nil
}
