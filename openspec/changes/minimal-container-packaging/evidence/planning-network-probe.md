# Planning network probe

The planning probe used throwaway TCP servers that returned the accepted peer address. It ran on rootful Docker Engine 29.6.0 and Compose 5.1.4 in WSL NAT mode. It did not build Correlia, test Engine 29.10.2 or run the Flutter console.

| Setup or control | Observed result |
|---|---|
| Wildcard listener on a Docker bridge, published to host `127.0.0.1` | The host connected. The service saw the bridge gateway, not loopback. |
| Separate container joined to that bridge | It dialed the service's container address on both its published and unpublished ports. |
| Separate container on an independent bridge, wildcard host-network control listener | It connected to the host's non-loopback IPv4 address. |
| Proposed layout, two host-loopback TCP ports forwarded via separate Unix sockets to a `none` namespace | The host reached both services. Both accepted peers were `127.0.0.1`. The private namespace had only `lo`, no routable address and no Docker port publication. |
| Independent dual-stack Docker peer against the proposed layout | Both host ports refused TCP on the peer network's IPv4 and IPv6 host addresses. A client joined to the private namespace could dial its loopback directly. |
| Compose health and completion ordering with the same shared-namespace pattern | The application waited for both dependency checks and the one-shot initializer. It reached healthy again after `down` and `up` and showed no Docker port publishers. |
| Windows curl to a throwaway host-network listener in WSL | An immediate IPv4 request failed. After Windows showed a listener at `127.0.0.1`, Windows curl reached it and the container logged peer `127.0.0.1`. `::1` did not connect. |

Only throwaway containers, networks, a socket volume and temporary files were used. The first Compose stop completed in reverse order. The second probe's overall command timed out during its final cleanup after it had recorded all services healthy; the remaining named test containers were removed explicitly. No existing Docker service or volume was used.

The shipped-bundle checks must repeat network isolation and lifecycle checks on both supported version pairs, then prove the Windows browser can load a snapshot and open its stream via the literal IPv4 URL on the owner's existing WSL setup.
