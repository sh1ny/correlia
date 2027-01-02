# Publish a release

Only the owner can publish a version of Correlia. Merging a pull request never creates a tag or a release. A release holds two files, `correlia-<version>-source.tar.gz` and `SHA256SUMS`, and never a compiled server ([ADR 0054](adr/0054-source-releases.md)).

A public version is spent for good. If it is wrong, fix it in the next version.

The rehearsal published `0.1.0-rc.1`. [0.1.0](https://github.com/sh1ny/correlia/releases/tag/v0.1.0)
is the first stable release. Neither version can be reused. See the [operator install instructions](../README.md#install-with-docker-compose)
to run a published release.

## Settings to make once

The owner makes both settings on GitHub before the first run and checks them again before every approval. The workflow cannot check them.

1. Under **Settings > General > Releases**, turn on release immutability. GitHub then signs each release and locks its tag and files.
2. Under **Settings > Environments**, create `release`. Allow only the branch `main` and no tags. Make `sh1ny` the only required reviewer and allow self-review. Do not let administrators bypass the rules.

If the environment is missing, GitHub creates one without protection. The workflow then finds no approval by `sh1ny` and stops, but do not rely on that alone.

## Prepare the version

In a pull request, set the version in `VERSION`, write `changes/<version>.md` and set the same tag in `tool/evaluation/bundle/compose.yaml`. CI fails if they do not match. A new plugin version needs its own [steps](../tool/packaging/README.md#the-plugin-tree).

Update the [README](../README.md) release link, download and verification commands,
archive name and unpacked folder in the same pull request. Check the console instructions,
screenshots and [offline walkthrough](project-preview.html) against the candidate.
Keep historical release links and examples of the old folder in upgrade instructions.

After the merge, check that GitHub's own archives of that commit leave out the excluded folders. Both commands must print nothing:

```bash
sha=<full commit SHA>
gh api "repos/sh1ny/correlia/tarball/$sha" | tar -tz | grep -E '^[^/]+/\.(agents|claude|codex|omp)/|event-v1\.0\.binpb$'
gh api "repos/sh1ny/correlia/zipball/$sha" > snapshot.zip && unzip -Z1 snapshot.zip | grep -E '^[^/]+/\.(agents|claude|codex|omp)/|event-v1\.0\.binpb$'
```

If either prints a path, stop.

## Publish

1. Start the workflow on `main`:

   ```bash
   gh workflow run release.yml -R sh1ny/correlia --ref main
   ```

   It runs all of CI on that commit and then waits. If a check fails, nothing is published.

2. Open the run. Its summary shows the version, the commit, the notes and two SHA-256 values, one for the archive and one for `SHA256SUMS`. Write down both values.
3. Build both packages from the packed files on Debian 12. Some build failures appear only on kernels older than Linux 6.10, and most CI runners have a newer one. Use an x86-64 server that you can throw away, with Docker. While the run waits, download its files and compare both SHA-256 values with the ones from step 2:

   ```bash
   gh run download <run-id> -R sh1ny/correlia -n correlia-source -D packed
   cd packed
   sha256sum --strict -c SHA256SUMS
   sha256sum correlia-*-source.tar.gz SHA256SUMS
   ```

   Unpack the archive, go into its folder and build there. Do not copy a build from another computer:

   ```bash
   uname -r
   docker info --format '{{.Driver}}'
   docker build -f tool/packaging/Dockerfile --target native \
     --output type=local,dest=../correlia-native .
   docker compose -f tool/evaluation/bundle/compose.yaml build correlia
   ```

   The kernel must be a 6.1 version and the driver `overlayfs` or `overlay2`. Write down both, the versions of Docker, Buildx and Compose, the commit, the two SHA-256 values and both results. If a build fails, do not publish. GitHub deletes the packed files one day after it packs them, so finish both builds and approve before then. If you start a new run and its files differ, build both again.

4. Check both settings again. Then approve the `release` job, or reject it.
5. The job creates a private draft, uploads both files, publishes the draft and checks GitHub's signature. GitHub's signature can take a moment to appear, so the job checks for it up to 13 times, ten seconds apart, and fails if the check never passes.
6. In an empty folder, check what the public gets. Compare the two printed values with the ones from step 2:

   ```bash
   gh release view v<version> -R sh1ny/correlia --json isDraft,isPrerelease,isImmutable,targetCommitish,assets
   gh release verify v<version> -R sh1ny/correlia
   gh release download v<version> -R sh1ny/correlia -p 'correlia-*-source.tar.gz' -p SHA256SUMS
   gh release verify-asset v<version> SHA256SUMS -R sh1ny/correlia
   sha256sum --strict -c SHA256SUMS
   sha256sum correlia-*-source.tar.gz SHA256SUMS
   ```

   The release must be immutable and have exactly two files. A release candidate must be a prerelease and must not be the latest release.

7. After the first release, check once that a wrong download is refused. Change a copy of `SHA256SUMS` and run `gh release verify-asset` on it. Change a copy of the archive and run `sha256sum --strict -c SHA256SUMS`. Both must fail.

## When a run fails

Never use **Re-run jobs** on a release run. GitHub would count the earlier approval again, so the workflow refuses a second attempt. Start a new run instead.

First find out what exists:

```bash
gh api --paginate 'repos/sh1ny/correlia/releases?per_page=100' --jq '.[] | [.id, .tag_name, .draft, .published_at] | @tsv'
git ls-remote --tags https://github.com/sh1ny/correlia "v<version>"
```

| What you find | What to do |
|---|---|
| No release and no tag | Fix the cause and start a new run. It needs a new approval. |
| A draft that was never public, and no tag | Delete only that draft, with `gh api -X DELETE repos/sh1ny/correlia/releases/<id>`. Check again that no tag exists. Then start a new run. |
| A public release | The version is spent, also when the job shows an error. Run the checks from step 6. Never delete the release, replace its files or move its tag. If something is wrong, publish the next version. |
| A tag without a release | Stop and find out where it came from. Do not move or reuse it. |

The Python version's tag `v1.0` stays as it is.

## Check the systemd install before 0.1.0

This is the manual checklist for the 0.1.0 release. CI installs the service on Ubuntu 24.04
on both CPU types. It cannot reboot and has no Debian, RHEL or second computer. To repeat the
manual checks, use two disposable x86-64 servers, one with Debian 12 and one with a RHEL 9
clone such as AlmaLinux 9. Record the commit, hashes, versions, results and any checks you
did not run. Do not record secrets or logs.

1. Prepare both servers with systemd, Docker and two other computers, one inside and one outside the network you will allow. On the clone `getenforce` must print `Enforcing`, now and after the reboot. Record `uname -mr`, `/etc/os-release`, `systemctl --version`, `getconf GNU_LIBC_VERSION`, `openssl version`, `psql --version` and `nats-server -v`.
2. Start the release workflow and leave it waiting for approval. Download its two packed files, compare both SHA-256 values with the run's summary and run `sha256sum --strict -c SHA256SUMS`. Unpack them on both servers. If the run expires, start a new one and compare its hashes. If the files changed, check again from the start.
3. Follow the [systemd guide](systemd.md) on each server up to the three addresses. On Debian 12 use the native folder that you built [before the approval](#publish). Build the clone's folder on the clone. Use its own PostgreSQL and NATS, and a [demo mailbox](sign-in.md#a-mailbox-for-local-development) as the mail server. Run `ss -lntp`. Ports 18080, 18082, 5432, 4222, 1025 and 8025 must listen only on `127.0.0.1` or `::1`. The two other computers must not reach 18080 and 18082. A firewall that refuses them does not prove how the ports are bound, so check both.
4. Become the first admin, sign out and sign in again with a mailed code. Send a firing alert with a unique name to the webhook, with the bearer in a private `curl` header file. It must return 202 and show an incident. Then run this in the unpacked source, which waits for the event and incident in the stream:

   ```bash
   python3 tool/packaging/test/probe.py delivery <alertname>
   ```

5. Set up HTTPS as in the guide, with one allowed network. Check `nginx -t`, sign-in and live updates from the allowed computer, and that `/readyz` returns 404 there. For this check only, let the other computer through the firewall on port 443. It must get 403. Try ports 18080 and 18082 again from both. On the clone look at `ls -Z`, `ps -eZ` and `ausearch -m AVC,USER_AVC -ts recent`. Stop at any refusal you cannot explain. Never switch SELinux to permissive.
6. Record `/proc/sys/kernel/random/boot_id` and reboot. The ID must change, and Correlia must be ready before you touch anything. The reboot removed the demo mailbox, so start it again. Sign in, find the incident and run the probe for the first alert again. Send a second alert and probe it. Check the ports and SELinux messages again. Then run `systemctl stop correlia`. It must be inactive with the result `success` and leave no process or port. Start it again.
7. Do this on one server only. Pause the senders and stop Correlia. Record what the stream holds, from the unpacked source, and then make the guide's backup:

   ```bash
   python3 tool/evaluation/test/jetstream_probe.py --digests > before.json
   ```

   Start everything again, send a third alert and check that it is in the console and the stream. Then restore the backup, but keep the senders paused and stop after NATS has started. Run the same command into `after.json` before you start Correlia. `cmp before.json after.json` must print nothing, which shows that the third alert is gone from the stream. Finish the restore. The console must show the first incident and not the third alert.

These checks do not cover an update to another version, going back over a changed database, arm64 on Debian or RHEL, Red Hat's own build, other clones, FIPS mode or your own SELinux policies.
