"""Forwards one PostgreSQL connection and drops it at its COMMIT.

Runs in the evaluation's PostgreSQL network namespace, listening on
127.0.0.1:15432 and forwarding to 127.0.0.1:5432. With `applied`, the
COMMIT reaches the server and its reply is withheld; with `dropped`, the
COMMIT never reaches it. Either way the client sees its connection close
after it sent COMMIT. Later connections are forwarded unchanged.
"""

import select
import socket
import sys

mode = sys.argv[1]
if mode not in ("applied", "dropped"):
    raise SystemExit("usage: commit_drop_proxy.py applied|dropped")
listener = socket.socket()
listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
listener.bind(("127.0.0.1", 15432))
listener.listen(8)
print("ready", flush=True)
dropped = False
while True:
    client, _ = listener.accept()
    upstream = socket.create_connection(("127.0.0.1", 5432))
    try:
        while True:
            ready, _, _ = select.select([client, upstream], [], [])
            if client in ready:
                data = client.recv(65536)
                if not data:
                    break
                if not dropped and b"COMMIT" in data.upper():
                    dropped = True
                    if mode == "applied":
                        upstream.sendall(data)
                        upstream.settimeout(10)
                        upstream.recv(65536)
                    print("dropped at commit", flush=True)
                    break
                upstream.sendall(data)
            if upstream in ready:
                data = upstream.recv(65536)
                if not data:
                    break
                client.sendall(data)
    finally:
        client.close()
        upstream.close()
