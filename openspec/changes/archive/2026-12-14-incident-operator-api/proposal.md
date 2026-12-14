# Proposal

## Why

M3 change 4 lets operators correct incident membership without losing alerts that automatic correlation is still processing. It proves COR-9 for merge and split and exercises COR-2 and COR-7 through the operator API. The owner judges the recorded-day replay at milestone close, after the read-only console is available.

## What Changes

- Expose typed incident calls for merge, split, link, acknowledge, unacknowledge, close, add note and list notes. Use separate, opt-in machine credentials until M4 adds sign-in and scoped access.
- Merge two open incidents of one rule, even across groups. Keep the chosen incident and close the emptied incident as merged. Split one of several firing members into its own linked incident without taking over automatic admission for the group.
- Commit each action's state changes, versions, activity and required delivery intents together. Deliver both sides of a merge or split, and one snapshot after a manual close. Refuse the action if the required copies cannot be queued.
- Keep one deadline across the transaction and make a repeated request safe after a lost reply. Prove successful and refused outcomes under real PostgreSQL concurrency.

## Capabilities

### New Capabilities

- `incident-operator-api`: access, action outcomes, version conflicts, retries and private notes.

### Modified Capabilities

- `incident-lifecycle`: atomic operator membership changes, manual links and lock scope.
- `incident-output`: versioned incident messages for merge, split and manual close.
- `incident-correlation`: revalidate a membership move during automatic correlation and keep durable first-crossing work when an operator action causes the crossing.
- `change-feed`: keep note text out of the general ledger and feed, and record operator changes without alert causes.
- `output-delivery`: queue operator effects with their own origin and retain the recorded bytes and destination through delivery and replay.

## Impact

The server gains generated operator RPCs, a separate credential setting, incident writer changes, and a forward SQL schema step for action records and outbox origin. NATS and webhooks retain their existing at-least-once delivery model. This change adds no screen, packaging, sign-in, roles, managed API keys or versioned REST endpoint.

## Decision Making

DECISION_MAKING: important

Source: setting

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Milestone boundary | Build the M3 operator calls and prove COR-9; keep presentation, packaging and M4 access control separate. | Ship operator screens or a public REST API now. | Medium | yes: sets the milestone boundary | user, dispatch and M3 roadmap |
| S2 | Merge | Merge open incidents of one rule across groups. Retire the source as merged, keep the target's owner and opening policy, and leave old notes and history on their original incident. New alerts still follow their own groups. Link incidents that cannot merge. | Merge only within the exact group, or move alerts between rules. | High | yes: changes membership and lifecycle | user, 2026-12-14, Ormy reply to `msg_b9709c4ff07d`, Q1 A |
| S3 | Split | Split one firing member into a new linked incident which admits no other alert. Refuse when the source has only one firing member. | Split the last firing member and close the source. | High | yes: changes membership and lifecycle | user, 2026-12-14, Ormy reply to `msg_b9709c4ff07d`, Q2 A |
| S4 | Publication | Queue both changed incidents for subscribed NATS and webhook destinations in the same commit as the action. | Keep merge and split visible only in the API and ledger, leaving a subscriber with the old membership and status. | High | yes: changes what subscribers can rely on | user, 2026-12-14, Ormy reply to `msg_b9709c4ff07d`, Q3 B |
| S5 | Access | Use separate opt-in incident credentials with the dead-letter API's machine bearer policy. Record the verified machine name in history. M4 replaces temporary access. | Give existing dead-letter credentials incident access. | High | yes: changes operator permissions | user, 2026-12-14, Ormy reply to `msg_b9709c4ff07d`, Q4 A |
| S6 | Existing incident rules | Keep D6, D8, D28, D30 and D37, cumulative observation counts over reopens, one ledger entry per effect, and bounded snapshots without sender data. | Reopen a closed incident, silence on acknowledgement, collapse rule memberships or include raw values in output. | High | yes: preserves approved behavior | user, dispatch and prior owner decisions |
| S7 | Ownership | Acknowledge claims ownership for the verified caller; another operator can take over, and unacknowledge clears ownership. The audit keeps both actors. | Allow assignment to another machine. | Medium | yes: controls who can change ownership | user, 2026-12-14, Ormy reply to `msg_2ec0035cc81c`, Q2 A |
| S8 | Notes | Incident operators can add and list private plain-text notes up to 4 KiB, including on closed and merged incidents. Only the protected note API returns the text. | Accept notes but defer reading them to M4. | High | yes: defines access to potentially sensitive text | user, 2026-12-14, Ormy reply to `msg_2ec0035cc81c`, Q3 A |
| S9 | Host counts after a rule edit | If a merge changes the host selector, use the moved alert's latest applied retained observation. If it has expired, move the alert without a host contribution until the next report. Keep existing retention. | Drop all contributions after a selector change or refuse merges when evidence has expired. | High | yes: changes counts after a merge | user, 2026-12-14, Ormy reply to `msg_2ec0035cc81c`, Q1 A |
| S10 | Publication on manual close | Queue one closed snapshot for every incident subscriber in the close transaction, under the same capacity and privacy rules as merge and split. An already closed incident changes nothing and produces no copy. Acknowledgement, unacknowledgement, standalone link and notes stay silent. | Keep manual close silent, leaving subscribers with the old status. | High | yes: changes the subscriber and close-refusal contracts | user, 2026-12-14, Ormy handoff `msg_127c95a9c5d9` |


## Design approval

The owner approved the reviewed design on 2026-12-14 with S10. Ormy relayed the approval in `msg_127c95a9c5d9`. Claude must recheck the amendments. Build authorization is separate.

## Storage admission amendment

The owner approved S11 on item 417. Reuse the shared watermark to refuse new mutations without a migration or new setting. Reads and committed replays stay available. The owner accepted a small overshoot between samples and deferred stronger limits to M10.

## Branch gate

Orca created `feat/incident-operator-api` before the Specwright gate. Specwright 0.39.1 (interface 3) reported a clean feature branch and refused the on-main check. Under the dispatch's manual-gate exception, the branch started at `2e32fe22f89ddec4ab5946910a6bbaa9429ddc90`, the tip of both local `main` and GitHub `main`. Neither main ref had an archive for this change. Code and planning share the worktree and use the installed pinned binary.
