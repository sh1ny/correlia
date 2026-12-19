# A6. Forwarded output and shutdown

Linux x86-64, Ubuntu 24.04 on WSL2, kernel `6.18.33.2-microsoft-standard-WSL2`, glibc 2.39. The scratch Go fixture used the `plugins` module pins: go-plugin v1.8.0 and gRPC
v1.83.2. The stock server listened on a private Unix socket. A stream interceptor wrote `out`
and `err`, each with a newline, to the redirected stdout and stderr when the client opened
`/plugin.GRPCStdio/StreamStdio`. The client read two messages into empty protobufs, inspecting
the unknown fields as bytes before sending a single `/plugin.GRPCController/Shutdown` request.

```text
08 01 12 04 6f 75 74 0a
08 02 12 04 65 72 72 0a
controller: rpc error: code = Unavailable desc = error reading from server: EOF
exit: 0
```

Tag `08` is field 1, a varint channel (1 stdout, 2 stderr). Tag `12` is field 2, four bytes here:
`out` or `err` followed by newline. The controller closed the transport before the client got a
reply. The fixture returned from `Serve` and exited 0. Check the process exit, not RPC success.
