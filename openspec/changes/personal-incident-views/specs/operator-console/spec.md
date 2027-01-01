## ADDED Requirements

### Requirement: Apply personal views as complete incident choices

The console SHALL offer All incidents, Waiting for my teams and Acknowledged by me before the person's saved views. Identify the first exact match of applied choices in display order. A different choice replaces the whole query and its drafts immediately. Do not write view metadata to history or show numbers on views.

#### Scenario: PV13 Built-in queries
- **WHEN** an admin in one team chooses All incidents, Waiting for my teams and Acknowledged by me
- **THEN** use defaults, then open with actual membership and no owner, then open with the caller as owner. Reset other criteria including grouping and order. Write one ordinary address per change and no private name or view ID

#### Scenario: PV14 History and edits
- **WHEN** a reader switches views with a draft and an expanded row, goes Back and Forward, edits severity in a saved grouped query, then clears
- **THEN** the switch discards drafts, closes details and starts at the top. History restores criteria. Editing leaves the saved copy alone and clears its selection unless another view matches. Clear retains order and group. Reselecting an identical query adds no entry or read

#### Scenario: PV15 Same criteria twice
- **WHEN** two names match a query, a built-in also matches, or the reader types without submitting
- **THEN** mark only the first matching choice, built-ins first. With no built-in match use the first matching saved name. A draft does not affect the mark. An unmatched query has no mark

#### Scenario: PV16 Reach every action
- **WHEN** a keyboard, touch or screen reader user visits the eight design widths with ten saved views and long names, in both themes at normal and double text
- **THEN** keep every choice and its full accessible name reachable, including the last removal. Distinguish focus from selection without color alone. Speak state, errors and action targets. No clipped action or horizontal page scroll. Keep row shortcuts local

### Requirement: Manage saved choices without losing the list

The console SHALL save only applied choices and confirm removal by name. Preserve the list, address and reading position on either write. Permit removal even for unsupported saved formats. Distinguish a known refusal from an unknown outcome and never automatically repeat a write.

#### Scenario: PV17 Save applied choices
- **WHEN** a reader saves with unsent text or times, submits a blank, long or duplicate name, then corrects it, or a competing tab fills the last place
- **THEN** explain privacy and what is saved, keep drafts through errors, focus the field on name errors and explain how to free a place at ten. Offer no eleventh save. A successful save leaves current criteria and panels intact

#### Scenario: PV18 Remove or cancel
- **WHEN** a reader cancels, then confirms removal of a selected or incompatible view
- **THEN** name the target in full, start on Cancel, keep built-ins immutable, never apply a view by removing it. Cancel sends nothing. Confirm once and restore focus to a surviving control. Keep the same list and recompute the match

#### Scenario: PV19 One outstanding write
- **WHEN** save or removal is pending, gets a busy refusal, succeeds or loses its reply while an earlier list read is still running
- **THEN** prevent duplicate submission. Allow explicit retry after a known busy refusal. After success or uncertainty request a subsequent list read and use only a read started after that outcome to settle it. Show uncertainty until checked. Never retry a write on a lost reply or claim success from a name alone

#### Scenario: PV20 Session and version
- **WHEN** the console receives a late read or write, a different access stamp, refusal, sign-out or a window lacking personal views
- **THEN** ignore obsolete responses. Clear private data and dialogs on rights or session replacement before another answer. Check admission and stamp before compatibility. Reject missing support with the existing server error, never interpret absence as empty or replace current data with the incompatible answer

#### Scenario: PV21 Offline and return
- **WHEN** a signed-in reader loses the connection, reconnects or another person signs in at the same address
- **THEN** label retained choices stale with the list, disable switching and writes offline and restore only after identity and list checks. Keep the visible address but no names, pending edits or status across people. Invalid links keep existing recovery controls instead of view actions
