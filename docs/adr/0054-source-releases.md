# 0054. Releases hold source, and every install builds it locally

- Status: accepted (2026-12-26)
- Extends: [ADR 0014](0014-linux-first-platform.md) and [ADR 0051](0051-production-compose-stack.md). ADR 0051's rules for data and recovery stay in force.
- Chosen by: user (change `signed-source-releases`: S1 to S4, the release signature in D4 and the end of the file comparison in D2). The rest of D1 to D5 are agent choices.

## Context

Correlia had one install path, a Compose bundle with a compiled image, and CI offered that bundle to anyone
signed in to GitHub. Operators need a download they can trust and build themselves. A systemd install comes
next, and it must not become a second product with its own contents.

## Decision

### One source archive for both installs (C3)

A release is a `git archive` of one commit on `main`, named `correlia-<version>-source.tar.gz`, and a
`SHA256SUMS` file. `VERSION`, `changes/<version>.md` and the default image tag in the Compose file name the
same version, and packing fails if they differ. The Compose install builds its image from that archive on
the operator's own computer. The systemd install will build from the same archive and the same Dockerfile.

No compiled Correlia server leaves a CI job or our machines. That covers release files, CI artifacts, caches,
build records and registries. An operator may move a private image between their own computers of one CPU
type.

### GitHub signs the release (D4)

The repository uses immutable releases. When the owner approves a run, GitHub publishes the two files and
signs a record of the tag, the commit and both checksums. Correlia has no signing key and makes no second
attestation. The signature proves where the source came from. It says nothing about an image that someone
built from it.

Nothing publishes by itself. A person starts the release workflow on `main`, the workflow runs all of CI on
that commit, and then it waits for the owner. A merge never creates a tag. A public version number is spent,
even if the release is deleted later.

### Go back only with matching data (C4)

Building a new version keeps the older image and its folder. An older image still must not start on newer
data. To go back, an operator restores the stopped backup of both volumes and the folder that belongs to the
old version, as in ADR 0051, and then uses the old image or builds it again from its verified source.

## Consequences

- The first install takes minutes of CPU time and several gigabytes of free disk space.
- Two builds of the same source can have different image IDs, because Debian packages and tools are
  downloaded at build time. We promise a checked source, not identical images.
- The two plugin files must match checksums in the source, so both CPU types install the same plugin.
- Checking a download needs GitHub's `gh` command and a GitHub login.

Reversal cost: high. Public versions and their signatures are permanent.
