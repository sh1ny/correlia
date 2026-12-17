# Windows Chrome through WSL

On 2026-12-17, the owner’s WSL distribution reported `nat` networking. Its Docker server reported Engine 29.6.0 with Compose 5.1.4. The test loaded the bundle built from `8c8be5d188` in [run 50048698934](https://github.com/sh1ny/correlia/actions/runs/50048698934), and started it in a separate `correlia-m3c6-` project.

The first IPv4 request from Windows to `http://127.0.0.1:18082/incidents` returned HTTP 200 without a retry. Windows Chrome for Testing 159.0.8154.107 then opened that URL with a temporary headless profile. The browser received and completed the HTTP 200 incident snapshot from port 18080 and observed HTTP 101 for the live wake-up WebSocket on that port. This run did not encounter the WSL forwarding delay seen in the earlier fixture probe.

Correlia exited with code 0 on stop. The test removed its own containers, volumes, loaded image and Chrome profile, and found no remaining Chrome process from its temporary directory. No Windows, WSL or Docker settings changed.
