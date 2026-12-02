# Proposal

## Why

Two Icinga 2 stream redaction tests replay an acknowledgement with a fixed sender timestamp. Once the seven-day lateness cutoff passed, the pipeline stopped emitting that acknowledgement and both tests timed out. This fix restores M2 verification of the captured Event Streams fixtures.

## What changes

- Retimestamp in-memory acknowledgement replays at test time and leave the stored captures byte-for-byte unchanged.
- Add a regression test with a far-future receipt time and check the rest of the suite for captures with the same cutoff risk.
- Keep the existing redaction assertions and seven-day policy.

## Capabilities

### New capabilities

None.

### Modified capabilities

None. The Icinga 2 Event Streams contract is unchanged.

## Impact

Icinga 2 test fixtures and tests only. No production code, configuration, or dependency changes.

## Decision Making

DECISION_MAKING: important

Source: setting

### S1: Scope

- **Choice:** Fix the expiring replays and scan for the same problem elsewhere. Keep the redaction assertions, capture bytes, and late-evidence policy.
- **Rejected:** Change the product policy to admit expired capture evidence.
- **Reversal cost:** Low.
- **Important:** no
- **Chosen by:** user
