package main

import (
	"context"
	"errors"
	"slices"
	"time"

	"github.com/nats-io/nats.go"
	"github.com/nats-io/nats.go/jetstream"
)

const (
	streamName = "CORRELIA_EVENTS"
	// Leaves room for JetStream's own files in the broker's 1 GiB store.
	streamBytes = 900 * 1024 * 1024
)

var streamSubjects = []string{"correlia.v1.ev.>", "correlia.v1.incident.>"}

func setupStream() error {
	connection, err := nats.Connect("nats://nats:4222", nats.Timeout(4*time.Second), nats.NoReconnect())
	if err != nil {
		return errors.New("JetStream connection failed")
	}
	defer connection.Close()
	js, err := jetstream.New(connection)
	if err != nil {
		return errors.New("JetStream client setup failed")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	stream, err := js.Stream(ctx, streamName)
	if errors.Is(err, jetstream.ErrStreamNotFound) {
		_, err := js.CreateStream(ctx, jetstream.StreamConfig{
			Name: streamName, Subjects: streamSubjects, Storage: jetstream.FileStorage,
			Duplicates: 10 * time.Minute, MaxBytes: streamBytes, Discard: jetstream.DiscardOld,
		})
		if err != nil {
			return errors.New("JetStream stream creation failed; check broker health and storage")
		}
		return nil
	}
	if err != nil {
		return errors.New("JetStream stream lookup failed")
	}
	info, err := stream.Info(ctx)
	if err != nil {
		return errors.New("JetStream stream configuration lookup failed")
	}
	config := info.Config
	slices.Sort(config.Subjects)
	if len(config.Subjects) != 2 || config.Subjects[0] != streamSubjects[0] || config.Subjects[1] != streamSubjects[1] ||
		config.Storage != jetstream.FileStorage || config.Retention != jetstream.LimitsPolicy ||
		config.MaxBytes != streamBytes || config.Discard != jetstream.DiscardOld ||
		config.MaxMsgs > 0 || config.MaxMsgsPerSubject > 0 || config.MaxAge > 0 ||
		config.Duplicates < 10*time.Minute || config.Sealed || config.NoAck || config.Mirror != nil || len(config.Sources) != 0 {
		return errors.New("existing CORRELIA_EVENTS stream is incompatible; configuration and data were left unchanged")
	}
	return nil
}
