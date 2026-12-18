# 0046. Every method has an access rule, checked at dispatch

- Status: accepted (2026-12-18)
- Supersedes in part: [0044](0044-local-container-evaluation.md) (console access policy, published ports, the rule against new credentials for existing volumes, restore).
- Qualifies in part: [0017](0017-alert-and-incident-state-model.md) (wake-up delivery and watermark release, below) and [0042](0042-incident-operator-actions.md) (how long machine credential files stay).
- Chosen by: user (change `accounts-and-sign-in`, design D9, D10, D14, D15, D25, D28).

## Decision

Every generated RPC and stream method is wrapped at dispatch. A method with no `methodAccess` entry is refused.
One check takes the caller, the action and the resource and returns a scope; change 2 (teams) wraps that check
rather than adding another.

Sessions guard the console's reads. The former console access policy splits in two: sessions guard console
reads, and the rule simulator and mapping preview keep a local rule until M4 change 5. The local rule accepts no
`Origin` or a listed one and refuses any other.

Until M10, every Correlia listener binds loopback only. A non-loopback bind is refused before it happens, and a
process refuses to start otherwise. M10 must replace this rule, not drop it.

## The single-user host

On a native run the host is for one person until M10. The sign-in docs and the bundle docs carry one table of
what a local program can do with each thing it may hold:

| What a local program holds | What it can do |
|---|---|
| No session | Ask for a code for any address; spend the shared guessing budget |
| An unused code | Sign in its own address while the code is live |
| The first-admin token | Start the first-admin claim with any mailbox while no admin exists |
| A cookie or session secret | Act as that session until it ends |
| A public session handle alone | Nothing; it signs nobody in |
| The inbox password | Read the evaluation inbox, including live codes |
| The service secret | Verify codes and open Insights |
| A machine credential | Act within that credential's scopes |
| The service user's account | Act on the server side itself, including standing in for the database the `access` commands use |

Loopback does not separate users of the same host. A service on another port of the same host name receives the
console's cookie, and different cookie names do not stop that. Script on the console origin can make calls
through the browser without reading the cookie. Any local caller can spend the shared guessing budget and stop
new sign-ins for up to 10 minutes at a time. The demo's mail sink has no password and shows every code to every
local caller. Raising a person's role raises the authority of their live sessions and of a pending code, so an
admin who suspects a copied session or code ends that person's sessions first, which also voids the pending
code; this does not help when someone else controls the person's mailbox. A code request gives the same public
status and response data for every address, not the same timing; this is a stated residual risk and no
artificial delay is added.

## The evaluation bundle

ADR 0044's console access policy no longer guards console reads; sessions do. The relay and the private network
stay. Correlia's listeners bind loopback inside the container too. The bundle publishes three loopback ports, the
API, the web console and the mail inbox, instead of two.

Setup may add a missing inbox password to an install whose volumes exist. This is the one exception to 0044's
rule against new credentials for existing volumes. A restore ends every session before the stack starts.

## Upgrades

Old and new api or all processes never serve one installation together. The native upgrade and rollback notes
stop every old listener first. The observable condition is: no process of the old build in the process list, and
nothing listening on the old build's ports.

## Machine credentials

The machine credential files stay as a temporary exception until API keys replace them in M4b change 1. ADR 0042
kept them until M4 adds authenticated users and scoped automation; the roadmap and strategy R23 later moved scoped
automation to M4b change 1, and this ADR records that refinement.

## Qualifications of ADR 0017

ADR 0017's cursor, ordering, delivery to eligible streams and safety-pull rules stay. Two statements change:

- An api process pushes a wake-up when the watermark passes held-back activity only to a stream whose access
  verdict allows delivery at that moment. A wake-up withheld by the access gate is not owed later.
- Transaction limits end a stalled access transaction, but how soon the database releases it and the watermark
  moves is measured, not bounded in time.

## Partial scopes for change 2

This change sets no narrower rule than strategy R24 (owner, 2026-12-18). Change 2 (teams) implements it:

- An alert is covered through any incident it belongs or belonged to. An alert never in an incident follows its
  team label and is open to everyone without one. A link to an uncovered incident shows only that a link exists.
  A refused read looks like not found.
- Member history of a covered incident shows a departed alert only with facts frozen when it left (summary,
  source, source address), captured in the transaction that ends the membership. Memberships that ended before
  that capture show those facts as unknown, never as the alert's current values.
- A membership change that changes what an open console may show, including a merge or split that moves many
  alerts in one activity entry, reaches the console as a bounded reload signal followed by a fresh authorized
  snapshot. Feed entries for alerts the reader may not see carry no id or detail and are not visible under
  `none`. The cursor is kept and a failed reload leaves no revoked row shown.
- A link, merge source, split target, `alsoIn` entry or departure destination naming an uncovered incident has a
  redacted shape with no id in snapshots, feeds, member refreshes, cached console state, tooltips, semantic
  labels and routes.
- The alert record gains a team-label field that distinguishes an absent label from unavailable evidence, and a
  label-only change invalidates open views.

The scope interface itself is specified in the method-access requirement on the single check, and the Origin
rule in the method-access requirement on hosts and origins.
