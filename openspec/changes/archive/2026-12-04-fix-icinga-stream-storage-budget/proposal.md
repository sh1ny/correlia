# Proposal

## Why

A healthy Icinga 2 stream can keep its pending count low while completed raw bodies, canonical events and delivered output copies accumulate. The sampled database watermark does not reserve space for the next batch or for work the pipeline already accepted. Issue #75 is part of M10 hardening for 1.0, alongside load and soak qualification and partition maintenance. A deterministic acceptance test will cover more than two retention windows; milestone-wide load and soak qualification remains at M10 close.

## What Changes

- Use the existing `disk_budget_bytes` and watermark to bound retained payload bytes plus the space needed to finish accepted work. Compare sampled database size with projected writes before accepting new work.
- Include retained delivered copies in the shared ceiling. Delivery acknowledgement still releases the separate per-output backlog allowance; only retention releases the stored copy's shared charge.
- Report shared storage pressure before committing a raw row or receipt that would exceed the envelope. Keep accepted work drainable and preserve existing pending, failure and replay protection.
- Failed raw rows retain their body charge and evidence but release unused completion capacity. Explicit raw replay reserves capacity again before requeueing; delivery replay is unchanged.
- Document the boundary: the payload ceiling is not a physical disk quota. PostgreSQL indexes, WAL and unrelated writes are outside its guarantee.
- Prove a draining Icinga 2 stream can pause below the pending-row cap, reclaim expired completed data and resume without losing accepted observations.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `source-ingress`: shared admission accounts for retained and reserved bytes before accepting a new write.
- `durable-pipeline`: shared storage accounting follows committed retained payloads through processing and reclamation.
- `icinga2-event-streams`: the shared envelope applies even when the stream and its destination drain promptly.
- `dead-letter-operations`: explicit raw replay reserves new completion capacity; protected status distinguishes retained payload bytes from outstanding allowances.

## Impact

Shared admission, pipeline effects, output notices, PostgreSQL queue accounting and retention, storage pressure status and readiness, and the Icinga 2 stream guide. No new configuration key, separate Icinga-only quota, or change to retention durations and per-output backlog policy.

## Decision Making

DECISION_MAKING: important
Source: setting

### S1: Storage contract

- Choice: Keep the existing disk setting and watermark. Enforce a shared retained-plus-reserved payload ceiling and check sampled database size with projected writes.
- Rejected: Promise a physical disk quota, which PostgreSQL sampling cannot enforce.
- Reversal cost: high.
- Important: yes, changes the operator-visible admission and storage contract.
- Chosen by: user. The owner selected option A in decision 1.

### S2: Acceptance scope

- Choice: Cover a draining Icinga 2 stream with an output across two retention boundaries in the regression suite. Keep the existing unfinished-work protection.
- Rejected: Treat existing retention tests and an independent watermark test as enough to close #75.
- Reversal cost: medium.
- Important: yes, defines the acceptance condition.
- Chosen by: user, in the planning assignment for #75.

## Release Notes

### Changed

- Stop all Correlia writers while the upgrade counts retained payloads in place. The maintenance window grows with retained data. Raw replay can now report storage pressure and leave the failure unchanged until there is capacity. (#75)
- A configured storage budget must leave 16 MiB per pending raw row plus its body below the watermark. For example, 10 GiB at the default 85% fits at most about 540 pending rows before other usage. (#75)

### Fixed

- Icinga 2 stream admission pauses before accepting work that cannot fit the shared storage budget, even if the pipeline and outputs keep up. Delivered copies count until retention removes them. (#75)
