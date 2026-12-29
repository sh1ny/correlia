# Proposal

## Why

An admin who types `rol` instead of `role` gets HTTP 200 and removes a team member by accident (#193). Fix M4 change 2f before 0.2.0, while no client depends on this call. Keep the M4 test of every call and its minimum role passing.

## What Changes

- **BREAKING** Require an explicit action on `teams.setMember`. Reject missing, misspelled, null and unknown roles without changing membership. The proposed removal value is `"remove"`.
- Update the admin script, sign-in guide and 0.2.0 notes. Replace the HTTP test that records accidental removal with a refusal test.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `teams`: require an explicit role or removal.

## Impact

The endpoint, People, generated Dart bindings and test callers change. The same five calls still require an installation admin. No screen, other endpoint fix, migration, dependency, release or version bump. Issues #188, #190 and #191 stay separate.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Break the unreleased null convention

- **Choice:** Protect admins and their scripts against mistakes before 0.2.0. No compatibility period.
- **Rejected:** Keeping null as removal would still turn an absent value into a destructive instruction.
- **Reversal cost:** Low before release.
- **Important:** yes, changes what callers send.
- **Chosen by:** user, 2026-12-29. The owner approved the form on 2026-12-29.
