# Review

## Metadata

- **Round:** 2 of 2
- **Prior round:** Round 1 reviewed `2e906058b4` and returned `REVISE` with one blocker. The moved job runs `remote_https_only` on Python 3.10.12, where both WebSocket length conversions in `network_probe.py` raise `TypeError` without a byte order.
- **Reviewer:** Opus 5.6, a separate reviewer commissioned by the coordinator
- **Reviewed:** plan `0f26b30795` against `065f0e7b` and its changes since `2e906058b4`. Report: `correlia-older-kernels-plan-review-2.md`. Read only, no build.

## Findings

### Critical (blocking)

None. D2 and task 1.3 name both calls and add `'big'`.

### Moderate

None.

### Suggestions

1. Repeat task 1.2 only when the Dockerfile, the installer or the plugin inputs change.
2. Run `ci.yml` by hand on the pushed branch, or use the pull request's run, before ticking task 1.3.
3. The moved job may print `overlay2` and the Debian guest `overlayfs`. Both use the kernel's overlayfs.
4. Any Debian 12 kernel of the 6.1 line will do. Record the version.
5. The release step should say how to download the packed files and that GitHub deletes them after one day.
6. The runner table needs the new runner name and the native folder.

`tasks.md` takes in notes 1 to 4. The guides take in notes 5 and 6. The design is unchanged.

## Verdict

VERDICT: APPROVE

CHANGES_APPLIED: n/a
