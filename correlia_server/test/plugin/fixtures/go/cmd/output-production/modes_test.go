package main

import (
	"context"
	"io"
	"os"
	"path/filepath"
	"testing"

	pluginv1 "github.com/sh1ny/correlia/plugins/protocol/correlia/plugin/v1"
	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
)

type stdioRequest struct {
	grpc.ServerStream
	received bool
	end      error
}

func (s *stdioRequest) RecvMsg(any) error {
	if s.received {
		return s.end
	}
	s.received = true
	return nil
}

func TestStdioStatusAfterHalfClose(t *testing.T) {
	info := &grpc.StreamServerInfo{FullMethod: "/plugin.GRPCStdio/StreamStdio"}
	for mode, want := range map[string]codes.Code{"no-stdio": codes.Unimplemented, "stdio-failure": codes.Internal} {
		t.Run(mode, func(t *testing.T) {
			f := &fixture{mode: mode}
			// A request lost after its message but before EOF must not look
			// like the fixture's intentional trailers-only response.
			interrupted := &stdioRequest{end: context.Canceled}
			if err := f.interceptStream(nil, interrupted, info, nil); err != context.Canceled {
				t.Fatalf("interrupted request returned %v, want cancellation", err)
			}
			complete := &stdioRequest{end: io.EOF}
			if err := f.interceptStream(nil, complete, info, nil); status.Code(err) != want {
				t.Fatalf("completed request returned %v, want %v", err, want)
			}
		})
	}
}

type batches struct {
	grpc.BidiStreamingServer[pluginv1.DeliverRequest, pluginv1.DeliverResponse]
	ctx      context.Context
	received bool
	eof      bool
	sent     []*pluginv1.DeliverResponse
}

func (s *batches) Context() context.Context { return s.ctx }
func (s *batches) Recv() (*pluginv1.DeliverRequest, error) {
	if s.received {
		s.eof = true
		return nil, io.EOF
	}
	s.received = true
	r := &pluginv1.DeliverRequest{Sequence: 1}
	for _, id := range []string{"first", "reject", "last"} {
		r.Events = append(r.Events, &pluginv1.Event{EventId: id, Payload: []byte("bytes-" + id)})
	}
	return r, nil
}
func (s *batches) Send(r *pluginv1.DeliverResponse) error { s.sent = append(s.sent, r); return nil }

func TestDeliveryModes(t *testing.T) {
	for _, mode := range []string{"normal", "missing", "duplicate", "unknown", "repeated-sequence", "deliver-invalid-class", "reject-all", "secret-event-id", "end-after-answer", "end-without-answer", "answer-on-eof", "keep-deliver-open"} {
		t.Run(mode, func(t *testing.T) {
			f := &fixture{configured: true, mode: mode, marker: filepath.Join(t.TempDir(), "mode")}
			ctx, cancel := context.WithCancel(t.Context())
			defer cancel()
			stream := &batches{ctx: ctx}
			if mode == "keep-deliver-open" {
				cancel()
			}
			err := f.Deliver(stream)
			if mode == "keep-deliver-open" {
				if err != context.Canceled {
					t.Fatal(err)
				}
			} else if err != nil {
				t.Fatal(err)
			}
			if mode == "end-without-answer" {
				if len(stream.sent) != 0 || stream.eof {
					t.Fatal("answered or waited for EOF")
				}
				return
			}
			count := 1
			if mode == "repeated-sequence" {
				count = 2
			}
			if len(stream.sent) != count {
				t.Fatal(stream.sent)
			}
			if stream.eof == (mode == "end-after-answer") {
				t.Fatal("wrong completion boundary")
			}
			if mode == "answer-on-eof" || mode == "keep-deliver-open" {
				if _, err := os.Stat(f.marker + ".entered"); err != nil {
					t.Fatal(err)
				}
			}
			r := stream.sent[0].Results
			n := 3
			if mode == "missing" {
				n = 2
			}
			if len(r) != n {
				t.Fatal(r)
			}
			if r[1].Outcome != pluginv1.DeliveryOutcome_DELIVERY_OUTCOME_REJECTED || r[1].ErrorClass == "" {
				t.Fatal("lost must-reject", r)
			}
			switch mode {
			case "duplicate":
				if r[1].EventId != r[0].EventId {
					t.Fatal(r)
				}
			case "unknown":
				if r[0].EventId != "unknown" {
					t.Fatal(r)
				}
			case "secret-event-id":
				if r[0].EventId != "fixture-secret" {
					t.Fatal(r)
				}
			case "deliver-invalid-class":
				if r[1].ErrorClass != "Bad-Class" {
					t.Fatal(r)
				}
			case "reject-all":
				for _, item := range r {
					if item.Outcome != r[1].Outcome {
						t.Fatal(r)
					}
				}
			}
		})
	}
}

func TestHealthAndInformation(t *testing.T) {
	f := &fixture{mode: "long-health-reason", configured: true}
	answer, err := f.CheckHealth(t.Context(), &pluginv1.CheckHealthRequest{})
	if err != nil || !answer.Serving || len(answer.Reason) != 300 {
		t.Fatal(answer, err)
	}
	f.mode = "secret-in-info"
	config, err := f.Configure(t.Context(), &pluginv1.ConfigureRequest{ConfigJson: []byte(`{"subject":"alerts"}`), Secrets: map[string][]byte{"token": []byte("fixture-secret")}})
	if err != nil || config.ConfigurationInfo["stream"] != "fixture-secret" {
		t.Fatal(config, err)
	}
}
