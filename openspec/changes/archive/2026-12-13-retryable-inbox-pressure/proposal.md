# Proposal

## Why

Docker Alertmanager 0.35.1 stopped after one attempt when Correlia returned `429` for inbox age, count or source-rate pressure. In each run on `1559861`, the alert resolved before the next group flush and Correlia never received its firing state. Fix this before M3 change 4 so temporary ingress pressure does not silently omit alerts from the Alertmanager-to-incident path in M3's Docker exit criterion. This does not replace the owner's replay check at milestone close.

## What Changes

- Return `503` with `Retry-After` for shared inbox pressure on all webhook routes, as for storage and blocking-output pressure today.
- Return `503` instead of `429` for an over-budget `alertmanager` source. Other source kinds keep `429`. Authentication, malformed request and payload-size errors keep their existing responses.
- Keep inbox and storage pressure distinct in protected queue status, per-request logs and process-local ingress counters.
- Verify delivery before the next group flush with real Alertmanager, including a rate-limited alert that creates one incident after recovery.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `source-ingress`: classify transient inbox and Alertmanager rate refusals as retryable HTTP failures without changing admission bounds.
- `workspace-tooling`: make the demo expect `503` for both inbox and storage pressure and check the distinct reasons.

## Impact

Shared webhook admission, ingress diagnostics, source setup and the enrichment demo. No change to pull admission, storage accounting, queue limits, the worker scheduling from PR #110, issues #111 and #112, or M3 change 4. No migration or new runtime dependency.

The standard Specwright gate expects to create the branch from a clean `main` checkout. This Orca workspace already had the approved `bugfix/retryable-inbox-pressure` branch. The manual check verified a clean tree, a repo-local planning root, no prior active or archived change, and an exact match to the remote `main` tip `1559861d02a988bab0ef327fc61aec04f0dcda8a`. The pinned `sw` 0.39.1 interface 3 ran from a private workspace bootstrap.

## Decision Making

DECISION_MAKING: important

Source: setting

### S1: Shared inbox pressure

- **Choice:** Return `503` with `Retry-After` for shared inbox count or age pressure on all webhook routes. The owner approved this on 2026-12-13.
- **Rejected:** Keep `429`; real Alertmanager stops the notification instead of retrying it.
- **Reversal cost:** Low in code, but reverting would restore the observed alert loss.
- **Important:** yes, changes the sender-facing HTTP contract.
- **Chosen by:** user

### S2: Per-source rate refusal

- **Choice:** Return `503` with the existing whole-second `Retry-After` for `alertmanager` sources over budget. Keep `429` for every other source kind. The owner's decision on 2026-12-13 was "Yes, Alertmanager only".
- **Rejected:** Keep `429` for Alertmanager, which can lose over-budget groups. Return `503` for all kinds, which could prompt more senders to retry without changing how much work their buckets admit.
- **Reversal cost:** Low in code; clients can observe a different response and change their retry behavior.
- **Important:** yes, changes the sender-facing HTTP contract.
- **Chosen by:** user
