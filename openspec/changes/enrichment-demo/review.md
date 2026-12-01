# Review

## Metadata

- **Round:** 9
- **Prior round:** Round 8 required repairs to broker exit ordering, retained-stream recreation tests, and TLS validation and compatibility tests.
- **Reviewer:** Codex, independent read-only design review.
- **Reviewed:** D16, D17, A8, C11, the NATS inspection protocol, both spec deltas, and task group 7. I checked D15 and task 6.5 for preservation. Runtime qualification remains pending. [Design](design.md) · [Workspace tooling delta](specs/workspace-tooling/spec.md) · [NATS integration delta](specs/integration-nats/spec.md) · [Tasks](tasks.md)

- **Receipt:** Codex CLI 0.172.0; OMP skipped as the current runtime; model and thinking left at CLI defaults (actual settings not reported); process group `session`; no extra arguments or settings overlay.

## Findings

### Critical (blocking)

None.

### Moderate

None.

### Suggestions

None.

## Verdict

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

1. **Broker exit ordering.** D16 and the workspace tooling delta make receipt of the stop command by the exact broker attempt the intentional-stop boundary. The broker attests receipt over its owned stdin lease, and the guard proves exit, reaping, and log drain. Check mode waits for both proofs and remaining owned-resource cleanup before printing a pass. Bare EOF still permits clean shutdown and later sweep. Task 7.2 keeps the Enter-wait case and forces the final-phase broker exit before intentional stop, with exit notification delayed across that boundary. It requires a non-zero exit, owned-child teardown, and suppression of the applicable action in each case: recoveries or the pass message. [D16](design.md#d16-authenticate-the-demo-broker-on-every-connection) · [Private demo broker](specs/workspace-tooling/spec.md#requirement-private-demo-broker) · [Group 7](tasks.md#7-broker-and-stream-identity)
2. **Retained-stream recreation.** Task 7.1 uses event barriers after capture and before consumer setup, and during an active retained read. Replacement payloads are distinguishable and reuse sequence numbers. The setup case must fail on fresh generation metadata. The reset case must observe a replacement payload at per-row validation before the generation failure. Both require non-zero exit and no replacement payload on stdout. Qualification fails if immediate recreation on the pinned broker can repeat the full creation timestamp. D17 keeps one deadline and preserves explicit-count behavior. [D17](design.md#d17-bind-a-retained-read-to-its-stream-generation) · [Inspection protocol](design.md#nats-inspection-and-stream-setup) · [Workspace tooling delta](specs/workspace-tooling/spec.md) · [Group 7](tasks.md#7-broker-and-stream-identity)
3. **TLS validation and compatibility.** Task 7.2 requires rejection before any dial when a valid CA precedes malformed or unexpected PEM material. It names private-root success, wrong IP SAN under the configured CA, and ambient-root-only success with the field omitted and rejection with it set. It retains omitted-field plain NATS and credentials coverage. The same-port replacement case still requires an observed reconnect with pending work and checks for stream changes, printed rows, stored publishes, and acknowledgements. This preserves the owner's per-run TLS choice in `e6344` and C11's ordinary trust behavior when the optional setting is absent. [D16](design.md#d16-authenticate-the-demo-broker-on-every-connection) · [Optional private NATS trust root](specs/integration-nats/spec.md#requirement-optional-private-nats-trust-root) · [Group 7](tasks.md#7-broker-and-stream-identity)
4. **Earlier owner decisions.** D15 still permits private database root reuse only after attempt-specific rollback proof. Task 6.5 remains unchecked and owner-only. [D15](design.md#d15-prove-a-pre-ready-bind-rollback-separately) · [Task 6.5](tasks.md#6-browser-validation-and-owner-check)