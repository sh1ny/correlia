# Review

## Metadata

- **Round:** 2 of 2, 2026-12-25
- **Prior round:** Round 1, 2026-12-25, REVISE with five blockers. Round 2 closed all five and returned REVISE with one new blocker.
- **Reviewer:** Claude Opus 5.6 in both rounds, independently commissioned by the coordinator.
- **Reviewed:** Round 1 checked the plan at `1675b9a03e` against main at `8c46be51`. Round 2 checked the fixes through `d5fa5f3033`. The reviewer tried disposable setups, not the Correlia image or a test suite.

## Findings

### Critical (blocking)

Round 1, closed by the reviewer in round 2:

1. Automatic recovery was missing. The owner chose manual startup. Q1 gives the outage warning and restart commands.
2. The image lacked `curl`. D1 and task 2.2 install it instead of `postgresql-client`.
3. The root startup copy and runtime volume were unnecessary. D6 uses one `chown` and read-only mounts.
4. A full JetStream store would stop accepting output. D2, Q2, PC9 and case 10 require 900 MiB and oldest-first discard.
5. A plugin version change could strand pinned work. D5 finishes old work before replacement and updates the version, revision and snapshot guard.

Round 2: An authenticated-mail installation could not restart in a fresh shell after reboot. Compose requires four settings that the shell no longer has. The reviewer confirmed that Compose reads them from the installation's `.env` without an export.

### Moderate

None reported.

### Suggestions

The coordinator will put these five nonblocking notes in the build brief:

1. Add `--noproxy '*'` to both local `curl` health checks.
2. On partial setup, restore matching files if either production data volume exists. Only if neither exists, remove `.private` with `sudo` and rerun `./setup`.
3. Check that the local image is loaded before writing any file.
4. Use `sudo` for the backup command so `tar` can read `.private/server`.
5. Show `chmod 600 .private/smtp.password` before the password file's `chown`.

## Required Changes

The reviewer supplied two exact edits: distinguish a copied `.env` from the installation's own file in D5 and tell the operator in D7 to persist the four nonsecret settings there, never the password.

CHANGES_APPLIED: n/a

## Rebuttals

No rebuttals.

## Verdict

On 2026-12-25, Claude Opus 5.6 checked commit `84d2d1dabb`. Both passages matched the requested wording exactly at `design.md` lines 112 and 152. The old "inherited `.env`" wording was gone. Nothing else in the design changed since `d5fa5f3033`. The only other change was the addition of `review.md`. The reviewer closed the last blocker. The owner decides when to start the build.

The reviewer wrote `PASS` under the coordinator's brief, which offered only `PASS` and `REVISE`. `PASS` means approved with no open blockers, the verdict Specwright calls `APPROVE`.

VERDICT: APPROVE
