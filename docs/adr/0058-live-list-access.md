# 0058. Live lists send only what a person may read and start again when their roles change

- Status: accepted (2026-12-27)
- Supersedes: the part of [ADR 0017](0017-alert-and-incident-state-model.md) that lets every feed reader receive every activity entry and that counts all of them in the "held back" signal. Also the part of [ADR 0048](0048-signed-in-console-access.md) that lets every signed-in person read all entries of `alertConsole.feed` and `incidentConsole.feed`.
- Extends: [ADR 0055](0055-team-access-and-actions.md) and [ADR 0057](0057-team-scoped-reads.md).
- Chosen by: user (change `team-scoped-live-views`: S1, S2, D1, D3, D5, D6, D7 and D8). D2 and D4 are agent choices.

## Context

ADR 0057 checks teams when a list is read in full, but not when a list is updated. The alert feed still sent
every change to everyone who was signed in. The incident feed could still name a hidden incident, and both
feeds counted hidden entries. An open page also kept its old rows after a role changed.

## Decision

### A feed page holds readable entries only (S1, D1, D2)

Correlia applies the check in SQL before it sorts and limits a page, and before it looks for one more entry
or for entries that are held back. The person, their roles, the entries, the current rows and the totals come
from one database snapshot.

- An alert entry needs a readable alert. The current alert and the current roles decide, not those at the
  time of the entry.
- An incident entry needs a readable incident. An entry about a new link also needs the linked incident to be
  readable. Other entries stay, but never name a hidden incident.
- `heldBack` and `more` count only entries this person may read.
- A page that is not full moves the cursor to the watermark, so hidden entries are not read again. The form of
  a cursor does not change. A cursor gives no rights.

The wake-up is still sent to everybody and still has no content. Its timing can show that something happened.

### Notices from Correlia are for installation admins (S2)

Entries about failed work, queues, outputs, matcher rules and plugins belong to no team. From 0.2.0 only an
installation admin gets them in the alert feed, also when there are no teams. The incident feed never had them.

### A note stays private (D7)

The owner was asked: "Hide from viewers, in the alert API too, that a note was added?" The answer on
2026-12-27 was: "Yes, hide it". An entry about a note needs the right to act on that incident, which is also
the right to read the note. The incident feed never sends it. A step in the version of an incident can still
suggest that there is a note.

### A list says which roles it used (D3, D4)

Each list reply has an `accessStamp`: a hash of the person, the installation role and all team roles. The
console compares it before it uses a reply. If it differs, the console drops both lists with their open
details, filters and positions, and reads both again. An old cursor would miss the earlier work of a team
that the person has just joined. A lost connection alone keeps the old rows, marked as stale. The stamp is
not a secret. Correlia does not accept it as input, store it or log it.

### Alerts reads its full list every 30 seconds (D5, D8)

Both lists still check every ten seconds. Every third check, Alerts reads the full list instead of the
changes. The owner was asked how often a list with more than 500 alerts should reload. The answer on
2026-12-27 was: "Every 10 seconds, as now".

### No warning for entries that are held back (D6)

The owner was asked: "Remove the warning on Alerts that recent changes may be missing?" The answer on
2026-12-27 was: "Yes, remove it". The full read shows current data even while entries are held back. "Delayed"
stays for a read that gets no answer. The API still has `heldBack`.

## Constraints for later changes

- **C1:** A new kind of feed entry must name the alert or incident that protects it, or need the right to read
  notices. A cursor or a stamp never gives access.
- **C2:** The stamp does not change when a team is registered for a key or when an incident crosses its
  threshold. Keep the regular full read until another signal covers both.
- **C3:** Teams still cannot be created. The rule in ADR 0055 stays in force until assignment has shipped and
  the full access exercise has passed.

## Consequences

- An integration that reads notices from the alert feed needs an installation admin.
- Any role change resets both lists, also without teams. The reader loses search, selection, position and open
  details.
- A person whose role changed can see the old rows until the next check, about ten seconds later. A page
  without a connection keeps them until it connects again.
- A long run of hidden entries costs a longer read, because PostgreSQL has to check each one. The incident
  feed stops after two seconds. A client then takes a snapshot instead of trying the same cursor again.
- All API processes must be upgraded together, and open consoles reloaded. An old console ignores the stamp.
- This change does not finish the separation between teams. Assignment and the full exercise are still to come.

Reversal cost: high, because an entry that was sent cannot be recalled and clients depend on the stamp.
