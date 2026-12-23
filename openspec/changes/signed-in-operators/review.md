# Review

## Metadata

- **Round:** 1
- **Prior round:** none
- **Reviewer:** cross-model CLI (Claude Opus 5.6, Claude Code, read-only)
- **Reviewed:**
  - **Change artifacts:** design.md, proposal.md, all five delta specs and their five baselines. operator-console and linux-image in part or as context.
  - **ADRs:** 0035, 0042, 0044 and 0046 in full. 0009, 0029, 0039 and 0043 by search only.
  - **Server:** both operator endpoints, `operator_runtime.dart`, `registry.dart`, `server.dart`, `people/*`, `console_access_policy.dart`, `incident_operator_repository.dart`, `queue_operations.dart`, the cited parts of the incident writers, schema 0002 and 0025.
  - **Callers and tests:** `tool/demo/{enrichment_demo,private_server,inputs,run_directory}.dart`, evaluation bundle, helper and cited tests, M2 lab files, sign-in test support.
  - **Docs:** cited parts of the architecture, roadmap, milestones and ingest guide.
  - Nothing was run.

## Findings

**What would an experienced operator set up here?** Much the same thing: normal accounts, the existing session module, one current-role check at the two endpoints, and a short script that signs in, does one operation and signs out. They would add no proxy, service account or token daemon. The bundle already has a mailbox (`compose.mail.yaml`). I found no simpler standard setup that covers all the requirements.

**What can we delete?**
- **The lab's `dead-list` command and its operator setup.** See Critical 1.
- **The demo's second person.** `firstAdmin.claim` already returns a session (`lib/src/people/first_admin.dart:101-126`), and an admin may make every operator call. Using that session removes the invite, the second code and the second sign-in from step 2.

The other parts trace to the brief. No other calls use the two retired credentials: `protocol.yaml` and the callers of `OperatorRuntime` confirm the twelve named ones.

### Critical (blocking)

1. **The migrated M2 lab command cannot sign in. Blocks under (a): the brief says the tools move over in this pull request.** Step 3 moves `dead-list` to code sign-in and says to "remove only" the lab's operator setup. The lab has no mail and no person.
   - `docs/verification/m2-real-feeds/server.sh:8-17` sets no SMTP port or sender, and the lab's `compose.yaml` has no mailbox. `SmtpSignInMail.fromEnvironment` therefore returns `NoSignInMail` (`lib/src/people/sign_in_mail.dart:116-119`).
   - No step claims a first admin on the lab's new database.
   - **Steps to failure:** follow the Rerun section of `REPORT.md`, start `server.sh all`, run `d dead`, then `d dead-list` as step 4 requires. No code can arrive, so the command never lists the row and the rerun stops there.
   - **Smallest fix:** cut the command. The lab already has a `p` helper that runs `psql` (`REPORT.md:87-101`), which can show the malformed row's metadata. The e2e tests cover the API. This needs no new mailbox or claim flow.

### Moderate

These are non-blocking notes, listed once.

1. **The upgrade text omits a loss of reach.** Today the operator calls check only readiness and the credential (`lib/src/pipeline/operator_runtime.dart:169-186`), and the guide tells callers to use the API port over TLS (`docs/ingest-pipeline.md:1654-1657`). The new local check also refuses `production` mode and non-loopback callers (`lib/src/console/console_access_policy.dart:9-18`). The shipped bundle runs in development mode on loopback, so it is unaffected. Another install could lose queue replay with no warning. Step 5 and the release notes should say so, and the limit belongs in `## Carried constraints` until M10.
2. **D2 makes a claim the code contradicts.** It says only owner and author fields show the reference. The console also returns the splitting actor (`lib/src/console/incident_console_reader.dart:195,334`) and prints "Split off from … by …" (`correlia_flutter/lib/src/incident_words.dart:130-143`). The unauthenticated console will therefore show `person:<uuid>` there and as the owner. That fits the brief, which asks for an ID and not an address, but the design should name both places and say the text is not a readable name.
3. **One D4 citation does not match its removal list.** `operator_runtime.dart:16-38,128-166,188-199` is cited for removing the file readers and the digest and overlap checks. Those are at lines 52-119, outside the ranges. Lines 34-38 include `pod`, `ready` and `secretStore`, which D4 keeps.

### Suggestions

1. The maintenance recipe needs Python 3 on the host. The bundle's stated requirements list only Linux, Docker and Compose (`tool/evaluation/bundle/README.md:3`). Add it there.
2. The Purpose of `dead-letter-operations` still says "an authorized machine". The delta changes requirements only, so correct that line when the specs are synced.
3. PK34 largely repeats PK26 and PK27. Its only new point is that each release uses its own access rules, so one shorter scenario would do.

**Checked with no finding:**
- **Role changes:** `changeRole` does not revoke sessions, so I3's demote-and-promote case works.
- **Receipts:** they are keyed by actor and UUID, so a `person:` reference cannot match an old machine receipt. The colon is outside the old name pattern.
- **Order of checks:** the design puts the person check before receipt, note and queue reads.
- **Demo sessions:** the demo writes its hashing values once per run, so one session survives its server restarts.
- **Leftover files:** once the staging branch is removed, nothing in the helper or server reads them.

## Verdict

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

1. In `design.md`, "Caller and upgrade sequence", step 3, replace the two sentences from "Update the lab's `dead-list`" through "an intake input (`drive.py:64`)." with:

   > Remove the lab's `dead-list` command (`docs/verification/m2-real-feeds/drive.py:88-89,143-149`) and its operator setup (`prepare.py:54-56` and `server.sh:11` in that directory). The lab has no mailbox or person, and the e2e tests cover the API. In the Rerun section of `REPORT.md`, step 4 reads the malformed row's metadata from `pipeline_dead_letter` with the existing `p` helper. Leave the recorded results unchanged. Keep `queue-token`, an intake input (`drive.py:64`).

2. In `design.md`, D5, delete the sentence "The lab can use the same local code exchange."

CHANGES_APPLIED: no

## Rebuttals

- Critical 1: fixed in the M2 lab paragraph of Caller and upgrade sequence, step 3. Use the existing mail settings, the lab's actual console origin and the existing first-admin flow. The proposed deletion would drop the native caller instead of migrating it and substitute a database query for the API proof. D5 still applies. Please recheck this correction.
- The three Moderate findings and three Suggestions are non-blocking under the owner's rules. Listed once above, not part of the fix round.