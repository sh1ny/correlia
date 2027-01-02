## ADDED Requirements

### Requirement: Apply personal views as complete incident choices

The console SHALL offer All incidents, Waiting for my teams and Acknowledged by me before the person's saved views. Identify the first exact match of applied choices in display order. A different choice replaces the whole query and its drafts immediately. Do not write view metadata to history or show numbers on views.

#### Scenario: PV13 Built-in queries
- **WHEN** an admin in one team chooses All incidents, Waiting for my teams and Acknowledged by me
- **THEN** use defaults, then open with actual membership and no owner, then open with the caller as owner. Reset other criteria including grouping and order. Write one ordinary address per change and no private name or view ID

#### Scenario: PV14 History and edits
- **WHEN** a reader switches views with a draft and an expanded row, goes Back and Forward, edits severity in a saved grouped query, then clears
- **THEN** the switch discards drafts, closes details and starts at the top. History restores criteria. Editing leaves the saved copy alone and clears its selection unless another view matches. Clear retains order and group. Reselecting an identical query adds no entry or read
- **AND** While the new list loads, or if its read fails, every view stays listed, selectable and removable

#### Scenario: PV15 Same criteria twice
- **WHEN** two names match a query, a built-in also matches, or the reader types without submitting
- **THEN** mark only the first matching choice, built-ins first. With no built-in match use the first matching saved name. Label later twins "Same choices as" with the first name. A draft does not affect the mark. An unmatched query says "No view". Never offer Save when a built-in matches

#### Scenario: PV16 Reach every action
- **WHEN** a keyboard, touch or screen reader user visits the approved V1 layouts with ten saved views and long names
- **THEN** the views stay outside Filters at every width. Put one button beside Incidents, before Save as view when offered and Search. Until the first answer show "Views" and "Loading your views." Keep every choice and its full accessible name reachable, including the last removal. Distinguish focus from selection without color alone. Speak state, errors and action targets. No clipped action or horizontal page scroll. Keep row shortcuts local
- **AND** use one nonmodal box. Tab leaves it. If a live update removes the focused view, focus the next view. An invalid link shows no view button

### Requirement: Manage saved choices without losing the list

The console SHALL save only applied choices and confirm removal by name. Preserve the list, address and reading position on either write. Permit removal even for unsupported saved formats. Distinguish a known refusal from an unknown outcome and never automatically repeat a write.

#### Scenario: PV17 Save applied choices
- **WHEN** a reader saves with unsent text or times, submits a blank, long or duplicate name, then corrects it, or a competing tab fills the last place
- **THEN** explain privacy, fixed opening dates, server storage of applied search text and which edits are not saved. Keep the name through errors and outside dismissal until Cancel or changed choices. Focus the field on name errors. At ten offer removal instead of an eleventh save and return with the typed name intact. A successful save leaves current criteria and panels intact

#### Scenario: PV18 Remove or cancel
- **WHEN** a reader cancels, then confirms removal of a selected or incompatible view
- **THEN** choose from a separate removal list, ask "Remove this view?", name the target in full and start on Cancel. Keep built-ins immutable. Cancel sends nothing. Confirm once and return focus to the view button unless resuming the full save form. Keep the same list and recompute the match

#### Scenario: PV19 One outstanding write
- **WHEN** save or removal is pending, gets a named refusal, succeeds, fails in any other way or loses its reply
- **THEN** prevent a second submission while it is pending. A named refusal keeps the draft. After success, close the form. After any other outcome keep the draft and say that Correlia could not confirm the change and the person should look at their views before trying again. After every outcome except a name or description refusal request one list read through the existing queue. Never repeat a write automatically

#### Scenario: PV20 Session and version
- **WHEN** the console receives a late read or write, a different access stamp, refusal, sign-out or a window lacking personal views
- **THEN** ignore obsolete responses. Clear private data on rights or session replacement before another answer. Check admission and stamp before anything else in the answer. If an answer has no collection of saved views, show its list by the existing rules, offer the three built-ins, and leave out saved views, saving and removal. Never present a missing collection as an empty one

#### Scenario: PV21 Offline and return
- **WHEN** a signed-in reader loses the connection, reconnects or another person signs in at the same address
- **THEN** allow choosing views offline like other filters. A different choice empties the list until reconnection. Keep unchanged rows marked stale. Wait for a live checked connection before saving or removing. Keep the visible address but no private names, pending edits or status across people. Invalid links keep existing recovery controls instead of view actions
