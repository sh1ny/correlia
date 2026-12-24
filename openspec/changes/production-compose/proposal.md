# Proposal

## Why

The evaluation stack puts PostgreSQL, NATS and Correlia on one isolated loopback interface. That blocks outgoing connections and takes two relays to serve a browser on the same machine. M10 foundations needs the compiled production image to run under Compose on both Linux CPUs. The owner judges the combined Compose and systemd installation and recovery exercise at milestone close, when both packages exist (`openspec/roadmap.md:157-175`).

**Planning status:** Partial scope, not approved for implementation. The coordinator will run the independent Opus 5.6 design review after the owner settles the remaining scope. Two rounds at most. A separate owner decision starts the build.

## What Changes

- **BREAKING** Replace the evaluation stack in `tool/evaluation` with production Compose. Use the existing Linux image, a normal project bridge, Docker Engine 28.3.3 or newer and only two host bindings: `127.0.0.1:18080` and `127.0.0.1:18082`. Delete both Go relays and their socket volume.
- Allow direct outbound connections. Keep PostgreSQL, JetStream and the optional demo services off host ports. Retain ordered startup, manual restart and console access under storage pressure.
- Use the packaged console's runtime API URL. Keep the signed-in M4 demo, real Alertmanager delivery and browser checks. Record the cross-port cookie risk in ADR 0049.
- Exercise both production listener choices with the compiled image. Run the shipped stack on both tested x86-64 Docker pairs and on native arm64.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `evaluation-packaging`: local installation, bridge networking, outbound access, signed-in operation and service lifecycle.
- `process-roles`: distinguish a default local production launch from the explicit Compose bind in the compiled proofs.
- `workspace-tooling`: isolate the packaging checks by project and require the shipped stack on both CPUs.

## Impact

`tool/evaluation`, `tool/packaging`, packaging workflows, `tool/test/ci_workflow_test.dart`, install and sign-in instructions, the ADR index and the decision superseding ADR 0044. No new application endpoint, Flutter client change, authentication exception or public service. The change keeps local image loading. It does not publish images.

## Decision Making

DECISION_MAKING: important
- **Source:** setting (`openspec/specwright.yaml`)

### S1: One local production stack

- **Choice:** Replace the bundle in place. Use Docker's normal bridge and publish only the two loopback endpoints. Allow direct outbound connections and remove the relays.
- **Rejected:** A second stack would leave two packages to support. The isolated namespace prevents normal DNS and outbound traffic.
- **Reversal cost:** high
- **Important:** yes, operators depend on the addresses, minimum Engine and network boundary. The owner approved this boundary for part 4.
- **Chosen by:** user

### S2: Keep the signed-in console local

- **Choice:** Use existing sessions and roles for every protected call. Record the accepted same-host cookie risk. Leave nginx, HTTPS, remote access and the sign-in limit and early reply in #148 to part 5. Releases, publishing and systemd belong to parts 6 and 7.
- **Rejected:** Exposing sign-in now would expose the existing sign-in bottleneck. A demo bypass would invalidate the browser proof.
- **Reversal cost:** high
- **Important:** yes, the owner set the scope and accepted the local risk on 2026-12-24.
- **Chosen by:** user

### S3: Exercise the image people install

- **Choice:** Run the compiled wildcard and local proofs against the same image. Retire the separate native stack when the shipped bundle covers its checks. Keep both supported Docker pairs and native CPU jobs.
- **Rejected:** Unit tests cannot show where the compiled server listens or what Docker publishes.
- **Reversal cost:** medium
- **Important:** yes, the owner requires the real-image proof and both architectures before the package can ship.
- **Chosen by:** user
