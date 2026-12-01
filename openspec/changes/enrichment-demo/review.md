# Review

## Metadata

Independent design review round 11 for `enrichment-demo`. Reviewed decision D19 and the Threat model in `design.md`, the `workspace-tooling` and `integration-nats` spec deltas, and the applicable acceptance map and owner task in `tasks.md`. This review covers planning artifacts only. Implementation and test results remain unverified. [D19](design.md#d19-review-the-demo-as-a-local-single-user-command) · [Threat model](design.md#threat-model) · [Workspace tooling delta](specs/workspace-tooling/spec.md) · [NATS integration delta](specs/integration-nats/spec.md) · [Tasks](tasks.md)

- **Receipt:** Codex CLI 0.172.0; OMP skipped as the current runtime. Requested and actual model and reasoning settings were not reported beyond the CLI defaults. No extra arguments or settings overlay.

## Findings

### Critical (blocking)

None.

### Moderate

None. The current planning artifacts address both changes required in round 10.

1. The threat model scopes connected-socket verification to demo-controlled HTTP clients, including the simulator CLI. The separate headless browser check still exercises the built Flutter app after a forced API bind retry at the same web origin, with ordinary caching. It checks that the app reaches the successful API, renders its fixture row, and sends no API request to the port thief. [Threat model](design.md#threat-model) · [Browser check](design.md#owned-serverpod-and-browser-paths) · [Tasks](tasks.md#6-browser-validation-and-owner-check)
2. The NATS deltas require private-trust clients to stay on the configured endpoint, even if an advertised alternate uses the same CA. The pending test plan observes TCP dials to an alternate loopback address advertised by a real private NATS topology. It covers setup, inspection, and publishing reconnect while a real outbox row is pending. Zero dials is the acceptance criterion, so an attempted connection that fails TLS would still fail the test. [Workspace tooling scenario](specs/workspace-tooling/spec.md#scenario-an-alternate-broker-endpoint-is-advertised) · [NATS integration scenario](specs/integration-nats/spec.md#scenario-an-alternate-broker-endpoint-is-advertised) · [Test map](tasks.md)
3. The adopted-writer scenario and its pending process-test row cover a descendant that outlives the exact server after a pre-ready bind failure and is subsequently reaped. The spec explicitly requires that the later reap leave rollback ineligible for retry, reuse, and sweeping. [Workspace tooling scenario](specs/workspace-tooling/spec.md#scenario-an-adopted-writer-is-reaped-after-the-failed-server) · [Test map](tasks.md)

The planning diff leaves the accepted guards intact, including path and listener identity, writer and shutdown proof, same-port broker replacement rejection, and the intentional stop acknowledgements. Task 6.5 remains unchanged, unchecked, and owner-only. Both new test-map rows correctly remain pending until implementation and verification. [Design](design.md) · [Workspace tooling delta](specs/workspace-tooling/spec.md) · [Tasks](tasks.md#6-browser-validation-and-owner-check)

### Suggestions

None.

## Verdict

VERDICT: APPROVE

CHANGES_APPLIED: n/a

## Required Changes

None.

## Rebuttals

None.