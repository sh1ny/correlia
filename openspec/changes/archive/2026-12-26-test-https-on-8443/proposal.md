# Proposal

## Why

Seven HTTPS tests fail when another program on the machine listens on port 443 ([issue 172](https://github.com/sh1ny/correlia/issues/172)). Some GitHub machines run such a program from boot, on `127.0.0.2:443`. Linux then refuses to publish the packaged nginx on `0.0.0.0:443`. A red run then says nothing about the change being tested.

One of the seven, `missing origin site or key never opens a fallback`, also failed once for a second reason. It asks Correlia for a page before Correlia is ready. [experiments.md](experiments.md) shows both failures forced on one machine, and what is still not proven.

This work supports every change in M4 and in the foundations lane. It does not advance an exit criterion itself.

## What Changes

- The tests publish the packaged nginx on host port 8443, through the override file they already write. The shipped `compose.https.yaml` keeps `443:443`.
- One new check reads the shipped files through Compose and requires that nginx publishes 443 to 443. The other tests no longer cover that.
- `missing origin site or key never opens a fallback` waits until Correlia is healthy before it asks for the page.
- The bundle's README tells an operator what to do when port 443 is in use.

Not in this change: product code, the shipped Compose files, the permanent CI workflows, the lowest supported Engine version (28.3.3), and any retry, skip, longer time limit or search for a free port.

We defend against two things. The first is a red run caused by a program on the machine that has nothing to do with Correlia. The second is a shipped file that stops publishing 443 without a test noticing.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. No requirement changes, so `.openspec.yaml` sets `skip_specs: true`. H18 in `evaluation-packaging` still says that only nginx publishes 443, and the new check tests it on the shipped files.

## Impact

Three files: `tool/evaluation/test/https_access_test.dart`, `tool/evaluation/test/network_probe.py` and `tool/evaluation/bundle/README.md`. One temporary workflow exists only on the branch and is deleted before the code review.

`feat/signed-source-releases` also changes the README, in other paragraphs. It does not change the two test files. It does replace `evaluation-verify.yml` and the bundle's image format, so the hosted proof runs before this branch takes in that work.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Move the tests, not the product

- **Choice:** Publish the tests' nginx on 8443. Keep `443:443` in the shipped file and check it once.
- **Rejected:** Stop GitHub's process in CI, which removes a part of their network setup that we do not control. Raise the lowest Engine version, which does not help, because every version fails the same way.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** user (stated in the task, 2026-12-26)

### S2: Tell operators about a busy port 443

- **Choice:** Add two sentences to the README: stop the other program, then recreate nginx with `--force-recreate`.
- **Rejected:** Leave it out. On Engine 29.6.0 a plain `up` then reports success while HTTPS stays down.
- **Reversal cost:** low
- **Important:** yes, users see it
- **Chosen by:** user (stated in the task, 2026-12-26)

### S3: Fix the second failure here

- **Choice:** Include the wait for Correlia's healthy state, because the failure was forced.
- **Rejected:** File it separately. The user asked for that only if the failure could not be shown.
- **Reversal cost:** low
- **Important:** no
- **Chosen by:** user (stated in the task, 2026-12-26)
