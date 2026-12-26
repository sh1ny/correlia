# Publish a release

Only the owner can publish a version of Correlia. Merging a pull request never creates a tag or a release. A release holds two files, `correlia-<version>-source.tar.gz` and `SHA256SUMS`, and never a compiled server ([ADR 0054](adr/0054-source-releases.md)).

A public version is spent for good. If it is wrong, fix it in the next version.

Do not publish `0.1.0` before the systemd install is finished. A public rehearsal with `0.1.0-rc.1` is optional and needs its own approval. A good rehearsal does not approve `0.1.0`.

## Settings to make once

The owner makes both settings on GitHub before the first run and checks them again before every approval. The workflow cannot check them.

1. Under **Settings > General > Releases**, turn on release immutability. GitHub then signs each release and locks its tag and files.
2. Under **Settings > Environments**, create `release`. Allow only the branch `main` and no tags. Make `sh1ny` the only required reviewer and allow self-review. Do not let administrators bypass the rules.

If the environment is missing, GitHub creates one without protection. The workflow then finds no approval by `sh1ny` and stops, but do not rely on that alone.

## Prepare the version

In a pull request, set the version in `VERSION`, write `changes/<version>.md` and set the same tag in `tool/evaluation/bundle/compose.yaml`. CI fails if they do not match. A new plugin version needs its own [steps](../tool/packaging/README.md#the-plugin-tree).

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
3. Check both settings again. Then approve the `release` job, or reject it. The packed files expire after one day.
4. The job creates a private draft, uploads both files, publishes the draft and checks GitHub's signature.
5. In an empty folder, check what the public gets. Compare the two printed values with the ones from step 2:

   ```bash
   gh release view v<version> -R sh1ny/correlia --json isDraft,isPrerelease,isImmutable,targetCommitish,assets
   gh release verify v<version> -R sh1ny/correlia
   gh release download v<version> -R sh1ny/correlia -p 'correlia-*-source.tar.gz' -p SHA256SUMS
   gh release verify-asset v<version> SHA256SUMS -R sh1ny/correlia
   sha256sum --strict -c SHA256SUMS
   sha256sum correlia-*-source.tar.gz SHA256SUMS
   ```

   The release must be immutable and have exactly two files. A release candidate must be a prerelease and must not be the latest release.

6. After the first release, check once that a wrong download is refused. Change a copy of `SHA256SUMS` and run `gh release verify-asset` on it. Change a copy of the archive and run `sha256sum --strict -c SHA256SUMS`. Both must fail.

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
| A public release | The version is spent, also when the job shows an error. Run the checks from step 5. Never delete the release, replace its files or move its tag. If something is wrong, publish the next version. |
| A tag without a release | Stop and find out where it came from. Do not move or reuse it. |

The Python version's tag `v1.0` stays as it is.
