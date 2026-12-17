# Review

## Metadata

- **Round:** 4 (recheck of the six round 3 Required Changes)
- **Prior round:** `APPROVE_WITH_CHANGES` with one Moderate finding and six Required Changes, `CHANGES_APPLIED: no`.
- **Reviewer:** cross-model CLI (Claude, `claude-opus-5-5`), fresh read-only context
- **Reviewed:**
  - **Change artifacts:** `design.md`, `specs/evaluation-packaging/spec.md`, the round 3 `review.md`, the Specwright review template, and the design review instruction in `schema.yaml`. I only searched `proposal.md`, `specs/workspace-tooling/spec.md` and `evidence/` for leftover dump wording and container-user statements.
  - **Source:** `correlia_server/schema/0002_activity.sql` (full), `0022_retained_storage.sql:1-260`, and `incident_console_reader.dart:45-94`. I also searched all schema steps for stored OIDs and transaction IDs.
- **Not checked:**
  - I ran no commands, containers, archives or restores. What I say about Docker, Compose, `tar` and PostgreSQL comes from knowledge of those tools, not from a test here.
  - I did not confirm that the pinned NATS image exits zero on SIGTERM, which upgrade step 5 requires. If it does not, the step stops before anything is changed.
  - I did not repeat the full design review.

## Findings

### Critical (blocking)

None.

### Moderate

None open. Round 3 finding M-1 (logical restore) is fixed:

- **The stored values are still the reason for a physical copy.** `pipeline_storage_child.child` is a table OID (`correlia_server/schema/0022_retained_storage.sql:14-19`), and settlement looks it up by that OID (`0022_retained_storage.sql:225-233`). `activity.txid` defaults to `pg_current_xact_id()` (`correlia_server/schema/0002_activity.sql:3`), and the feed compares it with the live watermark (`correlia_server/lib/src/console/incident_console_reader.dart:54-57,79-84`).
- **The new procedure preserves them.** It copies the whole data directory after a confirmed clean PostgreSQL stop. It then restores that copy under the same digest-pinned PostgreSQL 16 image. Table OIDs and the transaction counter are kept together, so restored rows still match.
- **No logical restore path remains.** The design mentions a dump only as an optional export for inspection, and forbids `pg_restore` for recovery.

### Suggestions

These can be handled when the runbook is written. Neither needs a design edit or affects the verdict.

- **S-1. Print different filenames for the upgraded-volume archives.** Restore step 1 asks for "separate archives" but reuses "the read-only tar commands above" (design.md:307). Those commands redirect to `correlia-pre-upgrade-nats.tar` and `correlia-pre-upgrade-postgres.tar` (design.md:296, 299). Pasting them unchanged would overwrite the verified pre-upgrade backups just before step 2 removes the volumes. The runbook should show full commands with names such as `correlia-upgraded-postgres.tar`, and use `set -o noclobber`.
- **S-2. Make the restore commands self-contained.** A restore may run in a new shell, so set `old_image` again there. Add `--user 0:0` to the four `tar` commands. They need root to read and recreate files owned by other users, and the design does not state the image's default user.

### Round 3 Required Changes

| Item | Status | Evidence |
|---|---|---|
| 1. Database archive | Applied | design.md:291-301 stops NATS and PostgreSQL, confirms both exited zero, and checks both exact volumes. It archives them read-only with numeric owners and records checksums. It also explains why a dump is not the restore source. Combining the two archives in one step is equivalent to the requested text. |
| 2. Restore step 1 | Applied | design.md:307 checks stored checksums and reads both complete archives with `tar -tf` before any volume is touched. |
| 3. Restore step 3 | Applied with an acceptable substitution | design.md:309-314 uses `docker compose create` instead of `docker volume create` with hand-written labels. See below. |
| 4. Restore step 5 | Applied | design.md:321. |
| 5. C6 | Applied | design.md:129 states the invariant, the reason and one destination, ADR 0044. |
| 6. PK31 | Applied | spec.md:145-149 has both wording replacements and the new check for pending input, retention and the feed. |

**The `docker compose create` substitution is sound.**

- It creates containers and volumes without starting them, so neither PostgreSQL's first-run initialization nor the broker can write to the volumes first.
- Compose applies its own project and volume labels. This removes the hand-labelling question that round 3 left unchecked.
- The order is correct. `docker compose down` has already removed the old containers, step 2 restores the old bundle files and removes the two exact volumes, and only then does `create` run.
- `--no-build --pull never` makes a missing image fail instead of being replaced. The upgraded volumes are already archived by then.
- Both extractions finish before `docker compose up --wait` starts any service.

## Verdict

All six changes are applied. The backup and restore procedure now keeps the database's physical identity, and PK31 tests the failures a logical restore would cause. No Critical or Moderate finding is open.

VERDICT: APPROVE_WITH_CHANGES

## Required Changes

All six round 3 items are applied and rechecked. There are no new Required Changes.

1. Upgrade step 5 archives the stopped database volume: applied.
2. Restore step 1 reads both complete volume archives: applied.
3. Restore step 3 restores the database volume before any service starts: applied, using `docker compose create`.
4. Restore step 5 forbids `pg_restore` for recovery: applied.
5. Carried constraint C6: applied.
6. PK31 wording and added check: applied.

CHANGES_APPLIED: yes

## Rebuttals

None.