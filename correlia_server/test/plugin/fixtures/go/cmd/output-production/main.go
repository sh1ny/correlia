// output-production is a stock go-plugin fixture for the production protocol.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"strconv"
	"strings"
	"syscall"

	"github.com/hashicorp/go-hclog"
	"github.com/hashicorp/go-plugin"
	pluginv1 "github.com/sh1ny/correlia/plugins/protocol/correlia/plugin/v1"
	"google.golang.org/grpc"
)

type fixture struct {
	plugin.NetRPCUnsupportedPlugin
	pluginv1.UnimplementedPluginServiceServer
	pluginv1.UnimplementedOutputServiceServer
	mode         string
	configured   bool
	healthMarker string
	version      string
	marker       string
}

func (f *fixture) GRPCServer(_ *plugin.GRPCBroker, s *grpc.Server) error {
	pluginv1.RegisterPluginServiceServer(s, f)
	pluginv1.RegisterOutputServiceServer(s, f)
	return nil
}

func (*fixture) GRPCClient(context.Context, *plugin.GRPCBroker, *grpc.ClientConn) (any, error) {
	return nil, errors.New("fixture has no client")
}

func (f *fixture) GetMetadata(context.Context, *pluginv1.GetMetadataRequest) (*pluginv1.GetMetadataResponse, error) {
	kinds := []string{"output"}
	if f.mode == "plain-stderr-live" {
		fmt.Fprintln(pipeErr, "plain")
	}
	if f.mode == "flood-stderr" {
		fmt.Fprint(pipeErr, strings.Repeat("{}\n", 350000))
	}
	if f.mode == "extra-stdout" {
		fmt.Fprintln(pipeOut, "extra")
	}
	if f.mode == "source" {
		kinds = []string{"source"}
	}
	schema := []byte(`{"type":"object"}`)
	if f.mode == "bad-schema" {
		schema = []byte("[]")
	}
	if f.mode == "large-metadata" {
		schema = []byte(strings.Repeat("x", 65537))
	}
	return &pluginv1.GetMetadataResponse{Name: "fixture", Version: f.version, Kinds: kinds, ConfigSchemaJson: schema}, nil
}

func (f *fixture) Configure(_ context.Context, r *pluginv1.ConfigureRequest) (*pluginv1.ConfigureResponse, error) {
	var config struct {
		StallConfigureMarker string `json:"stall_configure_marker"`
	}
	if err := json.Unmarshal(r.ConfigJson, &config); err == nil && config.StallConfigureMarker != "" {
		stall(config.StallConfigureMarker)
	}
	if string(r.ConfigJson) == `{"echo_configure_secret":true}` {
		secret := string(r.Secrets["token"])
		if secret != "sec3_fixture_private_canary" {
			return &pluginv1.ConfigureResponse{ErrorClass: "missing_expected_secret"}, nil
		}
		return &pluginv1.ConfigureResponse{ErrorClass: secret, FieldErrors: []*pluginv1.FieldError{{Field: secret, Message: secret}}}, nil
	}
	if strings.Contains(string(r.ConfigJson), `"unknown"`) {
		return &pluginv1.ConfigureResponse{FieldErrors: []*pluginv1.FieldError{{Field: "unknown", Message: "invalid"}}}, nil
	}
	switch f.mode {
	case "reject-class":
		return &pluginv1.ConfigureResponse{ErrorClass: "stream_missing", FieldErrors: []*pluginv1.FieldError{{Field: "token", Message: "invalid"}}}, nil
	case "reject-secret":
		return &pluginv1.ConfigureResponse{ErrorClass: "nats_auth_failed"}, nil
	case "reject-invalid-class":
		return &pluginv1.ConfigureResponse{ErrorClass: "Invalid-Class"}, nil
	case "reject-info":
		return &pluginv1.ConfigureResponse{ConfigurationInfo: map[string]string{"stream": "alerts"}}, nil
	}
	wantSecret := "fixture-secret"
	validConfig := string(r.ConfigJson) == `{"subject":"alerts"}`
	if string(r.ConfigJson) == `{"opaque":"\u0000","subject":"alerts"}` {
		validConfig = true
	}
	if string(r.ConfigJson) == `{"subject":"shared"}` {
		validConfig = true
		wantSecret = strings.Repeat("k", 32)
	}
	if f.mode == "reject" || !validConfig || string(r.Secrets["token"]) != wantSecret {
		return &pluginv1.ConfigureResponse{FieldErrors: []*pluginv1.FieldError{{Field: "token", Message: "invalid"}}}, nil
	}
	f.configured = true
	limits := &pluginv1.DeliveryLimits{MaxEventsPerBatch: 64, MaxBytesPerBatch: 1048576, MaxOutstandingBatches: 2}
	if f.mode == "large-limits" {
		limits.MaxEventsPerBatch = 10000
	}
	response := &pluginv1.ConfigureResponse{Accepted: true, Limits: limits, ConfigurationInfo: map[string]string{"stream": "ALERTS", "duplicate_window_ms": "120000"}}
	switch f.mode {
	case "secret-in-info":
		response.ConfigurationInfo["stream"] = string(r.Secrets["token"])
	case "secret-in-log":
		secret := string(r.Secrets["token"])
		fmt.Fprint(pipeErr, `{"value":"`, secret[:len(secret)/2])
		fmt.Fprintln(pipeErr, secret[len(secret)/2:], `"}`)
	case "extra-stdout":
		fmt.Fprintln(pipeOut, "extra")
	case "flood-stderr":
		fmt.Fprint(pipeErr, strings.Repeat("{}\n", 350000))
	case "small-limits":
		limits.MaxEventsPerBatch = 1
	case "info-boundary":
		response.ConfigurationInfo = map[string]string{strings.Repeat("a", 64): strings.Repeat("é", 128), "b": "1", "c": "1", "d": "1", "e": "1", "f": "1", "g": "1", "h": "1"}
	case "info-count":
		response.ConfigurationInfo = map[string]string{"a": "1", "b": "1", "c": "1", "d": "1", "e": "1", "f": "1", "g": "1", "h": "1", "i": "1"}
	case "info-key":
		response.ConfigurationInfo = map[string]string{"Bad-Key": "1"}
	case "info-long-key":
		response.ConfigurationInfo = map[string]string{strings.Repeat("a", 65): "1"}
	case "info-value":
		response.ConfigurationInfo = map[string]string{"stream": strings.Repeat("é", 129)}
	case "accept-class":
		response.ErrorClass = "stream_missing"
	case "accept-fields":
		response.FieldErrors = []*pluginv1.FieldError{{Field: "token"}}
	case "info-oversized":
		response.ErrorClass = "Invalid-Class"
		response.ConfigurationInfo = map[string]string{"stream": strings.Repeat("x", 65537)}
	}
	return response, nil
}

func (f *fixture) CheckHealth(ctx context.Context, _ *pluginv1.CheckHealthRequest) (*pluginv1.CheckHealthResponse, error) {
	if f.mode == "stall-health" {
		if f.healthMarker != "" {
			temp := f.healthMarker + ".tmp"
			if err := os.WriteFile(temp, []byte(strconv.Itoa(os.Getpid())), 0600); err != nil {
				return nil, err
			}
			if err := os.Rename(temp, f.healthMarker); err != nil {
				return nil, err
			}
		}
		<-ctx.Done()
		return nil, ctx.Err()
	}
	if f.mode == "exit-after-health" {
		go func() {
			fifo, err := os.Open(f.marker)
			if err != nil {
				panic(err)
			}
			if _, err = io.ReadFull(fifo, make([]byte, 1)); err != nil {
				panic(err)
			}
			os.Exit(0)
		}()
	}
	if f.mode == "long-health-reason" {
		return &pluginv1.CheckHealthResponse{Serving: true, Reason: strings.Repeat("界", 100)}, nil
	}
	return &pluginv1.CheckHealthResponse{Serving: f.configured}, nil
}

func (f *fixture) Deliver(stream grpc.BidiStreamingServer[pluginv1.DeliverRequest, pluginv1.DeliverResponse]) error {
	if !f.configured {
		return errors.New("not configured")
	}
	var previous uint64
	var held *pluginv1.DeliverResponse
	for {
		req, err := stream.Recv()
		if err == io.EOF {
			if f.mode == "keep-deliver-open" {
				f.entered()
				<-stream.Context().Done()
				return stream.Context().Err()
			}
			if f.mode == "answer-on-eof" && held != nil {
				return stream.Send(held)
			}
			return nil
		}
		if err != nil {
			return err
		}
		if req.Sequence <= previous || len(req.Events) > 64 {
			return errors.New("invalid batch")
		}
		previous = req.Sequence
		if f.mode == "end-without-answer" {
			return nil
		}
		if f.mode == "plain-stderr-on-deliver" {
			fmt.Fprintln(pipeErr, "plain")
		}
		if f.mode == "small-limits" {
			f.entered()
		}
		res := &pluginv1.DeliverResponse{Sequence: req.Sequence}
		for i, event := range req.Events {
			if string(event.Payload) != "bytes-"+event.EventId {
				return errors.New("payload changed")
			}
			result := &pluginv1.EventResult{EventId: event.EventId, Outcome: pluginv1.DeliveryOutcome_DELIVERY_OUTCOME_ACKNOWLEDGED}
			if f.mode == "mixed" && i == 1 {
				result.Outcome = pluginv1.DeliveryOutcome_DELIVERY_OUTCOME_RETRYABLE
				result.ErrorClass = "publish_timeout"
			}
			if f.mode == "mixed" && i == 2 {
				result.Outcome = pluginv1.DeliveryOutcome_DELIVERY_OUTCOME_REJECTED
				result.ErrorClass = "payload_too_large"
			}
			if event.EventId == "reject" || f.mode == "reject-all" {
				result.Outcome = pluginv1.DeliveryOutcome_DELIVERY_OUTCOME_REJECTED
				result.ErrorClass = "bad_payload"
				if f.mode == "deliver-invalid-class" {
					result.ErrorClass = "Bad-Class"
				}
			}
			res.Results = append(res.Results, result)
		}
		switch f.mode {
		case "missing":
			if len(res.Results) > 0 {
				res.Results = res.Results[:len(res.Results)-1]
			}
		case "unknown":
			if len(res.Results) > 0 {
				res.Results[0].EventId = "unknown"
			}
		case "duplicate":
			if len(res.Results) > 1 {
				res.Results[1].EventId = res.Results[0].EventId
			}
		case "secret-event-id":
			if len(res.Results) > 0 {
				res.Results[0].EventId = "fixture-secret"
			}
		case "answer-on-eof":
			held = res
			f.entered()
			continue
		}
		if f.mode == "hold-two" && held == nil {
			held = res
			continue
		}
		if held != nil {
			if err := stream.Send(held); err != nil {
				return err
			}
			held = nil
		}
		if err := stream.Send(res); err != nil {
			return err
		}
		if f.mode == "end-after-answer" {
			return nil
		}
		if f.mode == "repeated-sequence" {
			if err := stream.Send(res); err != nil {
				return err
			}
		}
	}
}

func stall(marker string) {
	if err := os.WriteFile(marker+".tmp", []byte(strconv.Itoa(os.Getpid())), 0600); err != nil {
		panic(err)
	}
	if err := os.Rename(marker+".tmp", marker); err != nil {
		panic(err)
	}
	if err := syscall.Kill(os.Getpid(), syscall.SIGSTOP); err != nil {
		panic(err)
	}
	select {}
}

func main() {
	mode := flag.String("mode", "normal", "fixture behavior")
	version := flag.String("report-version", "1.0", "version reported by GetMetadata")
	stallHandshake := flag.String("stall-handshake-marker", "", "test-only handshake stall marker")
	healthMarker := flag.String("health-marker", "", "test-only health arrival marker")
	marker := flag.String("marker", "", "fixture marker base")
	lease := flag.String("lease", "", "launcher lease socket")
	barrier := flag.String("pre-connect-barrier", "", "orphan probe barrier")
	leasedStall := flag.String("stall-handshake-leased-marker", "", "leased startup stall")
	flag.Parse()
	if *leasedStall != "" {
		*mode = "stall-handshake-leased"
		*marker = *leasedStall
	}
	if *stallHandshake != "" {
		stall(*stallHandshake)
	}
	f := &fixture{mode: *mode, healthMarker: *healthMarker, version: *version, marker: *marker}
	f.beforeServe(*lease, *barrier)
	plugin.Serve(&plugin.ServeConfig{
		HandshakeConfig: plugin.HandshakeConfig{ProtocolVersion: 1, MagicCookieKey: "CORRELIA_PLUGIN", MagicCookieValue: "correlia.plugin.v1"},
		Plugins:         plugin.PluginSet{"output": f},
		GRPCServer: func(options []grpc.ServerOption) *grpc.Server {
			return plugin.DefaultGRPCServer(append(options, grpc.ChainStreamInterceptor(f.interceptStream), grpc.ChainUnaryInterceptor(f.interceptUnary)))
		},
		Logger: hclog.New(&hclog.LoggerOptions{Level: hclog.Error, Output: io.Discard}),
	})
}
