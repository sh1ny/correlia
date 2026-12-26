# Both builds fail before the fix

Nobody rebuilt the baseline for this change. Two earlier checks on 2026-12-26 already show the failure. Their reports are in the owner's Mastermind workspace, under `projects`.

| | |
|---|---|
| Commit | `065f0e7b972dd80773b76fd5a63580dec563e454` |
| `correlia-0.1.0-source.tar.gz` | `1d4b91b7793201fbea2a168f0fa4096b4d743b0331e751699aca80d39cd0037b` |
| System | Debian 12, Linux 6.1.0-59, Docker Engine 29.10.2, Buildx 0.39.1, storage driver `overlayfs` |

Packing that commit again for this change gave the same archive hash.

`correlia-0.1.0-release-check.md`, "The build failure", built both packages from that archive. Both stopped at the step that installs `output-nats`:

```text
FileSystemException: O_TMPFILE unsupported, path = '/opt/correlia/plugins' (OS Error: O_TMPFILE, errno = 95)
```

`correlia-older-kernels-plan-review-1.md`, "Does the fix work?", repeated both builds on the same kernel version:

| Build | `065f0e7b` | With only D1 added |
|---|---|---|
| Native folder | fails, `O_TMPFILE`, errno 95 | passes |
| Compose image | fails, `O_TMPFILE`, errno 95 | passes |

[after.md](after.md) has the builds of this change.
