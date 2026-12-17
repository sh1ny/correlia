# Docker pair network qualification

The same throwaway socket and Compose fixture ran on the existing WSL Docker host and on a disposable Ubuntu 24.04 GitHub Actions runner. It used a `none` namespace, two Unix sockets and a host relay bound to IPv4 loopback. It did not build or run Correlia.

| Runner | Observed Engine | Observed Compose | Result |
|---|---|---|---|
| Owner's WSL host | 29.6.0 | 5.1.4 | Passed |
| [Disposable Ubuntu runner](https://github.com/sh1ny/correlia/actions/runs/50026921037), commit `8ad0cf7acd` | 29.10.2 | 5.8.1 | Passed |

On both hosts, Compose waited for the healthy dependencies and for the initializer to exit before starting the application fixture. Both TCP connections from the host, on ports 18080 and 18082, arrived at the application fixture from `127.0.0.1`. The private namespace had only `lo`, no path to either peer gateway and no published port or separately reachable address. A separate Docker peer reached both host control sockets over IPv4 and IPv6 and got `ECONNREFUSED` at all four fixture ports on each address. Compose stopped the listeners and their dependencies in reverse order, recreated the stack, and passed the startup and host probes again.

The local run did not alter the owner's Docker daemon. These observations qualify the network layout before relay implementation. The finished bundle still needs the real listeners, peer controls and lifecycle checks on both pairs.
