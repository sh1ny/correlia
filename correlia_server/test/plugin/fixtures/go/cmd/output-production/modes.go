package main

import (
	"context"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"strings"
	"syscall"

	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/types/known/emptypb"
)

// go-plugin redirects os.Stdout and os.Stderr after the handshake. Retain the
// original files to test the pipes independently of the forwarded RPC.
var pipeOut, pipeErr = os.Stdout, os.Stderr

func mark(path, text string) {
	if err := os.WriteFile(path+".tmp", []byte(text), 0600); err != nil {
		panic(err)
	}
	if err := os.Rename(path+".tmp", path); err != nil {
		panic(err)
	}
}
func (f *fixture) entered() { mark(f.marker+".entered", fmt.Sprint(os.Getpid())) }
func (f *fixture) lease(path, barrier string) {
	if barrier != "" {
		conn, err := net.Dial("unix", barrier)
		if err != nil {
			os.Exit(98)
		}
		fmt.Fprintln(conn, "pre-connect")
		_, err = io.ReadFull(conn, make([]byte, 1))
		conn.Close()
		if err != nil {
			os.Exit(98)
		}
	}
	conn, err := net.Dial("unix", path)
	if err != nil {
		mark(f.marker+".exit", "lease-connect-failed")
		os.Exit(98)
	}
	go func() { io.Copy(io.Discard, conn); mark(f.marker+".exit", "lease-ended"); os.Exit(98) }()
}
func (f *fixture) holdPipes() {
	conn, err := net.Dial("unix", f.marker+".sock")
	if err != nil {
		os.Exit(98)
	}
	f.entered()
	ready := os.NewFile(3, "ready")
	ready.Write([]byte{1})
	ready.Close()
	io.Copy(io.Discard, conn)
	os.Exit(0)
}
func (f *fixture) descendant() {
	read, write, err := os.Pipe()
	if err != nil {
		panic(err)
	}
	defer read.Close()
	cmd := exec.Command(os.Args[0], "--mode", "hold-pipes", "--marker", f.marker)
	cmd.Stdout = pipeOut
	cmd.Stderr = pipeErr
	cmd.ExtraFiles = []*os.File{write}
	err = cmd.Start()
	write.Close()
	if err != nil {
		panic(err)
	}
	if _, err = io.ReadFull(read, make([]byte, 1)); err != nil {
		panic(err)
	}
}
func crash() { syscall.Kill(os.Getpid(), syscall.SIGKILL); select {} }
func (f *fixture) beforeServe(lease, barrier string) {
	switch f.mode {
	case "stall-handshake-leased", "ignore-stdin", "close-stdout-stay", "silent-stay", "partial-stdout-stay":
		f.lease(lease, barrier)
		if f.mode == "close-stdout-stay" {
			pipeOut.Close()
		}
		if f.mode == "partial-stdout-stay" {
			fmt.Fprint(pipeOut, "bad")
		}
		f.entered()
		if f.mode != "ignore-stdin" {
			select {}
		}
		return
	case "ignore-cookie":
		os.Setenv("CORRELIA_PLUGIN", "correlia.plugin.v1")
	case "crash-on-cookie":
		crash()
	case "partial-stdout-exit":
		fmt.Fprint(pipeOut, "bad")
		os.Exit(1)
	case "fake-handshake-violation", "secret-handshake":
		fmt.Fprintln(pipeOut, "1|1|unix|/absent|grpc|fixture-secret")
		if f.mode == "fake-handshake-violation" {
			fmt.Fprintln(pipeErr, "plain")
		}
		io.Copy(io.Discard, os.Stdin)
		os.Exit(0)
	case "leak-output-descendant":
		f.descendant()
	case "hold-pipes":
		f.holdPipes()
	case "plain-stderr":
		fmt.Fprintln(pipeErr, "plain")
	}
	go func() {
		io.Copy(io.Discard, os.Stdin)
		if f.mode == "crash-on-eof" {
			crash()
		}
		if f.mode == "plain-stderr-on-exit" {
			fmt.Fprintln(pipeErr, "plain")
		}
		os.Exit(0)
	}()
}
func (f *fixture) interceptStream(srv any, stream grpc.ServerStream, info *grpc.StreamServerInfo, handler grpc.StreamHandler) error {
	if info.FullMethod == "/plugin.GRPCStdio/StreamStdio" {
		switch f.mode {
		case "forwarded-stdout-live":
			fmt.Fprintln(os.Stdout, "extra")
		case "forwarded-stderr-live":
			fmt.Fprintln(os.Stderr, "plain")
		case "forwarded-both-live":
			fmt.Fprintln(os.Stderr, `{"level":"info"}`)
			fmt.Fprintln(os.Stdout, "extra")
		case "no-stdio", "stdio-failure":
			// Returning trailers before the client half-closes makes grpc-go
			// reset the stream. A pending request write can then fail before
			// the client sees the status these modes are meant to exercise.
			for {
				err := stream.RecvMsg(&emptypb.Empty{})
				if err == io.EOF {
					break
				}
				if err != nil {
					return err
				}
			}
			if f.mode == "no-stdio" {
				return status.Error(codes.Unimplemented, "no stdio")
			}
			return status.Error(codes.Internal, "stdio failed")
		}
	}
	return handler(srv, stream)
}
func (f *fixture) interceptUnary(ctx context.Context, req any, info *grpc.UnaryServerInfo, handler grpc.UnaryHandler) (any, error) {
	if info.FullMethod == "/plugin.GRPCController/Shutdown" && (strings.HasPrefix(f.mode, "controller-") || f.mode == "exit-after-health") {
		file, err := os.OpenFile(f.marker+".count", os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0600)
		if err != nil {
			panic(err)
		}
		if _, err = fmt.Fprintln(file, "shutdown"); err != nil {
			panic(err)
		}
		if err = file.Sync(); err != nil {
			panic(err)
		}
		file.Close()
		if f.mode == "controller-unimplemented" {
			return nil, status.Error(codes.Unimplemented, "missing")
		}
		if f.mode == "controller-ignored" {
			return &emptypb.Empty{}, nil
		}
	}
	return handler(ctx, req)
}
