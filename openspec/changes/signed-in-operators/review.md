# Review

**Awaiting the owner.** Round 2 covered the plan recorded at `aa507e50`. It did not cover the formatting correction `44cec31a` that followed. That commit has not been reviewed. The owner will decide whether the prior review suffices or a separate check is needed. The corrected plan has no approval to build.

## Metadata

- **Round:** 2
- **Prior round:** Round 1 was APPROVE_WITH_CHANGES with one blocker, Critical 1 (M2 lab mail and account). It is closed in this round by the author's alternate fix.
- **Reviewer:** cross-model CLI (Claude Opus 5.6, Claude Code, read-only)
- **Reviewed:** only the Critical 1 correction.
  - **Change artifacts:** round 1 `review.md` with its rebuttals; in `design.md`, the M2 lab paragraph of Caller and upgrade sequence step 3, step 1 which it relies on, and D5.
  - **Lab files:** `REPORT.md`, `server.sh`, `drive.py` and `prepare.py` in `docs/verification/m2-real-feeds/`.
  - **Server and docs:** `config/development.yaml`, `lib/server.dart`, `sign_in_mail.dart`, `first_admin.dart`, `code_sign_in.dart`, `console_access_policy.dart`, `console_subsystem.dart`, `docs/sign-in.md`.
  - **Tests and console:** `test/support/sign_in_process.dart`, the sign-out part of `test/e2e/people_rpc_test.dart`, and a search of the console's routes and cookie setting.
  - Nothing was run.

## Findings

**What would an experienced operator set up here?** What the correction now describes: point the lab at a mailbox they already control, claim the first admin once in the lab console, then have the lab command sign in with a mailed code, list the row and sign out. I found no simpler standard setup that keeps the native caller.

**What can we delete?** Nothing further in this fix. It adds no mail service, invite or second person, and it already removes the operator file export and token generation. `queue-token` correctly stays because it is an intake input (`drive.py:64`).

### Critical (blocking)

None. **Critical 1 is closed, and the alternate fix is accepted by reviewer.** My round 1 remedy would have cut the command. The brief asks for callers to move over, so keeping `dead-list` as a signed-in caller fits it better. The path that failed in round 1 now works on paper:

1. **Mail:** the runner exports the SMTP settings before every start. `server.sh` keeps the inherited environment, and `SmtpSignInMail.fromEnvironment` accepts either port and sender, or all five settings (`sign_in_mail.dart:92-139`). `NoSignInMail` no longer applies when these are set correctly.
2. **Console origin:** the default list covers only ports 8082 and 8083 (`development.yaml:61-64`). The planned `SERVERPOD_ALLOWED_ORIGINS=http://localhost:18082` replaces it and matches the address the lab opens (`REPORT.md:80`). Plain HTTP cookies are already allowed in this mode (`development.yaml:59-60`).
3. **First admin:** each start prints a new setup token until the claim (`first_admin.dart:167-173`), and `server.sh:21` sends it to the private log. The lab's console build serves `/first-admin`. The claim is saved in `$LAB/pgdata`, so it survives the later restarts.
4. **Native sign-in:** `drive.py` calls `127.0.0.1:18080` without an Origin, which the local check allows (`console_access_policy.dart:41-59`). `codeSignIn.signIn` then returns a token usable as a bearer (`code_sign_in.dart:83-87`, `sign_in_process.dart:69-73,87-93`).
5. **Listing and sign-out:** D1 allows an admin, so the same person can list the malformed row. `signOutDevice` is the module call that stays enabled, and its e2e test shows that it ends that session (`people_rpc_test.dart:266-271`).

D5's sentence "The lab can use the same local code exchange" is now supported and can stay.

### Moderate

None in this recheck. The round 1 notes are non-blocking and are not reopened.

### Suggestions

None.

## Round 2 verdict for `aa507e50` only

> VERDICT: APPROVE

## Required Changes

None.

> CHANGES_APPLIED: n/a

## Rebuttals

- **Critical 1:** accepted by reviewer. The M2 lab paragraph in step 3 fixes the blocker with the existing mail settings, first-admin flow and console origin setting. Both round 1 required edits are superseded, including the deletion in D5.
- **Round 1 Moderate findings and Suggestions:** non-blocking, listed once in round 1 and not rechecked.