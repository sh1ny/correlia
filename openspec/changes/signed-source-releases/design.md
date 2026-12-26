# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | `.github/workflows/ci.yml:186-221` joins four consumers. Add one publisher. |
| T2 State | Yes | A draft can become an immutable release. Local images survive upgrades. |
| T3 Concurrency | Yes | CI fans out. Dispatches can overlap. |
| T4 Boundaries | Yes | `tool/evaluation/build.sh:26-40` hands over an image. Replace it with source. |
| T5 Volume | Yes | Operators keep old versions and backups. |
| T6 Risk | Yes | A public version is spent. A migration can change data irreversibly. |

TIER: FULL

## Context

Baseline `86145075` (#169). `P` = `tool/packaging`, `E` = `tool/evaluation`, `B` = `tool/evaluation/bundle`, `W` = `.github/workflows`. Differences from the earlier packaging plan:

| Earlier assumption | Current contract |
|---|---|
| Flat plugin, one CPU | #149 builds two CPU trees on x86-64, merges native libraries and installs both plugin files together (`P/stage.sh:44-72`). Keep both pins and native proofs. |
| STARTTLS only on 587, late code usable | #150 uses TLS on 465 and STARTTLS on every other remote port. Codes from a failed 15-second wait are unusable (`docs/sign-in.md:13-27`). |
| Production refused, peer address protects calls | #161 uses loopback except inside Compose. Keep POST, Origin, session and role checks (`docs/adr/0049-local-production-listeners.md:18-47`). |
| Adopt evaluation data, convert credentials and drain once | #164 creates `correlia-production` empty. Keep production data from 0.1.0. Drain only for a plugin bump, twice, with `psql` in PostgreSQL (`B/README.md:5-15,294-313`). |
| Offline stack and relays | Default bridge, ordinary DNS and NAT, PostgreSQL 16, 900 MiB drop-oldest JetStream, manual restart, separate demo and SMTP files (`docs/adr/0051-production-compose-stack.md:18-54`). |
| Inline HTTPS sample, public config or per-start flags | #169 already covers #148. Four calls per API, possible brief session lookup, early reply before mail. Stock nginx admits the listed network, including for config. Keep safe logs, rate limits, 443, Secure cookies and saved `.env` choices (`docs/adr/0052-restricted-https-access.md:17-57`). |
| One compiled download | `W/evaluation-build.yml:47-55,82-91` exposes two, for seven days and one day. Remove both. |
| Publish an index and native archives, allow stable before systemd | The owner chose source only. Both installs build locally. Part 7 precedes 0.1.0. Keep Specwright auto-release off (`openspec/specwright.yaml:202-217`). |
| Move HTTPS to foundations and check an evaluation upgrade | HTTPS is already there. No evaluation upgrade. Keep M4 local, metrics private, the restore drill in change 4 and Helm and replicas in the final pass. |

Keep #165, #170 and #172 out. They touch setup, HTTPS instructions and tests. The main push at [86145075](https://github.com/sh1ny/correlia/actions/runs/51835866554) hit #172 on port 443 on Engine 29.6.0. Do not waive that pair. Reconcile `teams-and-team-scope` on the roadmap, ADR index, locks, migrations, sign-in guide, CI tests and `E/test/lifecycle_test.dart:75-85,166-170`. Preserve its checks.

## Decisions

### D1: Archive the commit

- **Choice:** Use plain `git archive`, keep the repository layout and add the notices below.
- **Rejected:** A second curated tree duplicates Git's export rules and breaks relative paths.
- **Reversal cost:** medium
- **Important:** yes, affects redistribution.
- **Chosen by:** agent (coordinator recommendation for the owner)

In `E/build.sh`, use a clean checkout of the exact SHA, root `VERSION` and `changes/<version>.md` as the reviewed changelog. Require one canonical `X.Y.Z` or `X.Y.Z-rc.N` line, a matching default Compose tag and a nonempty notes file. Start with `0.1.0-rc.1`. The release PR updates the tag literal with VERSION. Plugin version and Flutter development build number stay independent. Export to an empty directory outside the tree:

```bash
version=$(<VERSION)
name=correlia-$version-source.tar.gz
git -c tar.umask=0022 archive --format=tar.gz --prefix="correlia-$version/" -o "$out/$name" "$GITHUB_SHA"
(cd "$out" && sha256sum "$name" > SHA256SUMS)
```

Use the explicit selected commit in place of `GITHUB_SHA` for local `mise run package:build`. The CI summary shows the full SHA, VERSION, notes link and `sha256sum "$name" SHA256SUMS` from the output directory. No rendering, repacking, host build or `image-reference`.

Set [export-ignore](https://git-scm.com/docs/gitattributes#_creating_an_archive) on `/.agents`, `/.claude`, `/.codex`, `/.omp` and `/contracts/baselines/event-v1.0.binpb`. Keep `/openspec`: removing it breaks 35 Markdown links in seven files, including README, CONTRIBUTING and the M2 report. Its schema has `openspec/schemas/specwright/LICENSE-OpenSpec`. The frozen descriptor embeds Google BSD and Buf Apache-2.0 definitions, including their source comments. Only the checkout's compatibility check and its tests need it (`docs/event-contract-tooling.md:47-48`), not either build. No reader link targets it. Say in that guide that `proto:check`, its compatibility tests and `mise run check` need a Git checkout. Test keys are fixtures, not operator credentials. [Automatic snapshots](https://docs.github.com/en/repositories/working-with-files/using-files/downloading-source-code-archives) use Git archive too, but are not the two signed assets.

#### Notice audit

At `4c3bac46ba`, after excluding the four tooling directories, the audit covered 2,241 tracked files. Searched the 2,226 text files for copyright, SPDX, licence/license, redistribution, permission, attribution, vendor, third-party, source URLs and copied/adapted/derived markers. Checked binary strings and types in six protobufs, seven PNGs and two fonts. The baseline above was the only binary with a licence marker. Keep both Atkinson OFL files and the embedded Geist and Literata notices in `docs/project-preview.html`. No other missing header found. This is our reading, not legal advice.

- Keep `LICENSE` and generated migrations. The coordinator compared SQL blocks ignoring whitespace. All blocks matching SSPL `serverpod` 4.1.0 also occur in the BSD auth packages. All 125 distinct JSON objects shared by our 27 migration files and that package, including 15 tables, also occur in `serverpod_auth_core_server` or `serverpod_auth_idp_server` 4.1.0. Use those BSD copies as the source. Add their identical full BSD-3-Clause notice, `Copyright 2025 The Serverpod authors`, to `THIRD_PARTY_NOTICES`. No schema gate. The SDK and dependency cache stay outside the archive.
- Both `definition.sql` and `migration.sql:3-7` under `correlia_server/migrations/20261222021726623-people-and-sign-in/` refer to the generator for `gen_random_uuid_v7()`'s MIT notice. Include the full notice from `serverpod_cli` 4.1.0 `lib/src/database/dialects/postgres.dart:795-820`, `Copyright 2023 Kyle Hubert <kjmph@users.noreply.github.com>`, scoped to that function.

### D2: One native Compose build

- **Choice:** Build in `B` with `docker compose build correlia`, then run `./setup`, save mail and optional HTTPS settings and run `docker compose up -d --wait`. Keep the existing setup boundary.
- **Rejected:** A host bootstrap needs SDKs, a checkout and a second image recipe.
- **Reversal cost:** medium
- **Important:** yes, changes installation and removes an existing check.
- **Chosen by:** agent (coordinator recommendation). The owner chose to drop the file comparison: "Drop the file-by-file image comparison in CI? Yes, drop it." (2026-12-26)

Use [Compose build](https://docs.docker.com/compose/compose-file/build/) on `correlia` alone, context `../../..`, dockerfile `tool/packaging/Dockerfile`. The shared image anchor in `B/compose.yaml:3-5,54-62` becomes `image: ${CORRELIA_IMAGE:-correlia:0.1.0-rc.1}` with `pull_policy: never`. Tests and maintainers override with unique `correlia:<tag>` names. Never save an override in an operator's `.env`. On Compose 5.1.4, `config --images correlia` returned PostgreSQL, NATS and Correlia twice. In `setup`, check the Engine first, then resolve the tag:

```bash
image=$(docker compose -f compose.yaml config --images | grep '^correlia:' | sort -u) ||
  fail 'Could not find a correlia:<tag> image in compose.yaml. Check CORRELIA_IMAGE.'
```

Fail before credentials if the image is absent and name the build command. `up` alone can build. Use `--no-build` for prebuilt fixtures. Replace every `image-reference` reader, including `E/test/console_sign_in.mjs:112,480` and `docs/sign-in.md:253`.

`P/Dockerfile.dockerignore` starts with `*`. [Re-include](https://docs.docker.com/build/concepts/context/#dockerignore-files) only the root pubspec and lock, six member pubspecs (`pubspec.yaml:8-14`), app Dart libraries and server entry points, production config, migration registry, SQL and JSON, console web and font assets, both Go modules' source and sums, plugin version and pins and needed build scripts. No whole workspace or bundle exception. A scratch-only `COPY . /` export on Engine 29.6.0 saw 453 inputs including all seven pubspecs and none of 15 planted paths. This tested the allowlist approach, not the product build.

1. Pin multi-platform base digests for Debian and official `golang:1.27.3-bookworm`. Retain the Compose dependency digests. The [Linux SDK list](https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json) only has Flutter 3.47.9 x64. Inside the builder fetch Flutter at commit `c197ca5199e9ee5661e865596c9c07294dfab51c`, check the commit and use its [native bootstrap](https://github.com/flutter/flutter/blob/c197ca5199e9ee5661e865596c9c07294dfab51c/bin/internal/update_dart_sdk.sh), bundled Dart 3.13.7 and engine `89c39edfdfae2949f6806e4a315c0c08522238b7`. Precache web, enforce `pubspec.lock`, keep `--no-pub --no-web-resources-cdn` and the loopback config (`P/stage.sh:27-35`). No product build-name override. Engine URLs are revisioned, not independently hashed here. Debian apt updates, tool downloads and image IDs may differ. No byte-for-byte image promise.
2. Reduce `P/stage.sh` to native assembly. Keep both Dart CLI bundles and reject conflicting library names. Build the helper natively and just the two static Go plugin files across CPUs with readonly modules, `go.sum`, `GOTOOLCHAIN=local`, trimmed paths and no VCS stamps (`P/stage.sh:37-61`). Check both reviewed hashes before the single plugin install. Fold `P/plugins.Dockerfile` into the native stages. Keep 10001, private modes, lock verification, libraries, password link and entry point. Changed plugin bytes require a version bump, updated example and drain notes (`P/README.md:21-23`). Part 7 can export a native folder from these stages.
3. With the owner's approval of 2026-12-26, delete the staged export, `P/image.sh`, `P/ci-containerd-store.sh`, OCI comparison and candidate tasks. Keep ELF checks on final image files, native execution and canonical installed lock verification against the same pins on each CPU. One LI3 test uses a scratch context export with the actual ignore file and plants private values before the real build. Scan build output, config, history and every decompressed layer of `docker image save`, including deleted files. Never export the image off the runner. Runtime canaries still cover arguments and logs.

### D3: Build where tests run

- **Choice:** One source artifact, three native builds. Share the first x86-64 pair's image with its native proof.
- **Rejected:** Four builds repeat work. Two would change the Docker daemon between pairs.
- **Reversal cost:** low
- **Important:** no, all proofs remain.
- **Chosen by:** agent

`W/evaluation-build.yml` uploads only the two files as `correlia-source` for one day. Use an explicit file list. Remove `correlia-candidate` and `correlia-evaluation`. Let old downloads expire and do not rerun their workflows. No compiled cache or Docker record uploads. Replace `W/linux-image.yml` and `W/evaluation-verify.yml` with one reusable consumer called explicitly for each runner:

| Runner | Engine / Compose | Proofs |
|---|---|---|
| `ubuntu-24.04` | 29.6.0 / 5.1.4 | Native x86-64, then first pair, separate receipts |
| `ubuntu-24.04` | 29.10.2 / 5.8.1 | Second pair |
| `ubuntu-24.04-arm` | 29.6.0 / 5.1.4 | Native arm64 |

Each downloads this run's artifact by name, verifies `SHA256SUMS` before extraction into `$RUNNER_TEMP` outside Git and builds from that root with no checkout mounts. Use the same-SHA harness, not its product files. Assert actual CPU and tool versions, sign in with a real mailed code, reject the wrong code, check both binds and delivery. Keep both browser, SMTP, HTTPS, isolation and restart runs. Use independent projects and release ports before the next suite. Preserve every result and receipt in `Linux verification` (`W/ci.yml:218-274`). No cross-job digest plumbing: [download-artifact v8](https://github.com/actions/download-artifact/blob/9000827ccba6bdab643e8b6fd33ac0654aef8333/action.yml) defaults digest mismatch to error. Both native tests check the same canonical lock and pins.

### D4: Publish the approved run

- **Choice:** Call CI from the release run. The owner approves a private draft publication through the protected job. GitHub signs the immutable release automatically.
- **Rejected:** Looking up earlier main runs can select unrelated evidence. A second signature adds workflow identity outside the agreed threat model.
- **Reversal cost:** high
- **Important:** yes, public versions cannot be recovered.
- **Chosen by:** agent (coordinator recommendation). The owner chose the signature: "Is GitHub's own release signature enough? Yes, only GitHub's own." (2026-12-26)

Before first use the owner enables [immutable releases](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases) and creates [environment `release`](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments): `main` branch only, no tags, sole reviewer `sh1ny`, allow self-review, no admin bypass. Confirm both settings before every approval. No settings change here. A missing environment can be auto-created unprotected. Checking immutability via API would need admin read, so keep that in the owner checklist. Review the version, changes, commit and both hashes. Even a rehearsal requires explicit approval. Do not approve stable before part 7.

Complete proposed `W/release.yml`:

```yaml
name: Release
on: workflow_dispatch
permissions: {contents: read}
concurrency: {group: release, cancel-in-progress: false}
jobs:
  checks:
    if: github.repository == 'sh1ny/correlia' && github.ref == 'refs/heads/main'
    uses: ./.github/workflows/ci.yml
  publish:
    needs: checks
    if: github.run_attempt == '1'
    environment: release
    runs-on: ubuntu-24.04
    timeout-minutes: 15
    permissions: {contents: write, actions: read, attestations: read}
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1
        with: {persist-credentials: false}
      - uses: actions/download-artifact@9000827ccba6bdab643e8b6fd33ac0654aef8333
        with: {name: correlia-source, path: dist}
      - shell: bash
        env:
          GH_TOKEN: ${{ github.token }}
          GH_REPO: ${{ github.repository }}
          SUMS: ${{ needs.checks.outputs.sums }}
        run: |
          set -euo pipefail
          version=$(<VERSION)
          tag=v$version
          gh api "repos/$GH_REPO/actions/runs/$GITHUB_RUN_ID/approvals" \
            --jq 'any(.[]; .state == "approved" and .user.login == "sh1ny" and any(.environments[]; .name == "release"))' | grep -Fxq true
          existing=$(git ls-remote --refs --tags origin "refs/tags/$tag")
          [[ -z $existing ]] || { echo "Tag $tag exists" >&2; exit 1; }
          drafts=$(gh api --paginate "repos/$GH_REPO/releases?per_page=100" --jq '.[].tag_name')
          if grep -Fxq "$tag" <<<"$drafts"; then echo "Release or draft $tag exists" >&2; exit 1; fi
          sha256sum --strict -c <<<"$SUMS  dist/SHA256SUMS"
          (cd dist && sha256sum --strict -c SHA256SUMS)
          flags=()
          if [[ $version == *-rc.* ]]; then flags=(--prerelease --latest=false); fi
          gh release create "$tag" "dist/correlia-$version-source.tar.gz" dist/SHA256SUMS \
            --draft --target "$GITHUB_SHA" --title "Correlia $version" \
            --notes-file "changes/$version.md" "${flags[@]}"
          gh release edit "$tag" --draft=false
          gh release verify "$tag"
```

- The job that packs the source passes the SHA-256 of `SHA256SUMS` through `ci.yml` as the output `sums`. It is the value the run summary shows the owner. The publisher compares it first, so another job that replaces the artifact with a matching pair cannot publish it.
- Add `workflow_call:` beside the three `W/ci.yml:10-24` events. [Local calls](https://docs.github.com/en/actions/reference/workflows-and-actions/reusing-workflow-configurations) use the caller SHA and context, so the group is `ci-workflow_dispatch-<run_id>`, distinct from `release`. Only PR runs cancel. Nested calls need only contents read. The existing final `always()` gate checks all results. [Dependencies](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax#jobsjob_idneeds) and the [implicit success check](https://docs.github.com/en/actions/reference/workflows-and-actions/expressions#status-check-functions) skip publication after failure or skip. Check [run_attempt](https://docs.github.com/en/actions/reference/workflows-and-actions/contexts#github-context) on the publisher itself: rerunning only a failed publisher reuses the run ID and its approval history. Dispatch again instead.
- [Review history](https://docs.github.com/en/rest/actions/workflow-runs#get-the-review-history-for-a-workflow-run) returns reviewer, state and environments. The [installation token permissions](https://docs.github.com/en/rest/authentication/permissions-required-for-github-apps) are actions read for that query, contents write for drafts, uploads and publication, attestations **read** for [release verification](https://cli.github.com/manual/gh_release_verify). No project key, OIDC or signing permission. GitHub binds tag, commit and assets on publication. Notes remain editable.
- [Release list](https://cli.github.com/manual/gh_release_list) includes drafts for writers but `--limit 100` can miss older ones. Use [paginated API](https://cli.github.com/manual/gh_api) over [all releases](https://docs.github.com/en/rest/releases/releases#list-releases). Both lookups are standalone assignments. Bash `-e` stopped on simulated lookup failures with statuses 29 and 37. Do not combine them with `local`, `export` or a conditional. `-F` matches dots literally.
- [Create](https://cli.github.com/manual/gh_release_create) with explicit draft and both filenames, then [publish](https://cli.github.com/manual/gh_release_edit) separately. This avoids automatic cleanup after a lost publish reply. A newer `main` cannot redirect the explicit target. GitHub can refuse an older commit whose workflow files differ. Dispatch anew, never broaden permissions.

### D5: Verify before extracting

- **Choice:** Verify the signed checksum file, then the named source. Keep old images and matching stopped backups.
- **Rejected:** An unsigned checksum cannot prove origin. An older image cannot undo a migration.
- **Reversal cost:** medium
- **Important:** no, follows the existing recovery contract.
- **Chosen by:** agent

The main README gives these three commands for an empty directory, substituting the chosen public version. Use [GitHub CLI 2.81.0 or newer](https://github.com/cli/cli/releases/tag/v2.81.0) from [GitHub's Linux packages](https://github.com/cli/cli/blob/trunk/docs/install_linux.md). Run `gh auth login` first, even for this public repo. Stop at any failure.

```bash
gh release download v0.1.0 -R sh1ny/correlia -p correlia-0.1.0-source.tar.gz -p SHA256SUMS
gh release verify-asset v0.1.0 SHA256SUMS -R sh1ny/correlia
sha256sum --strict -c SHA256SUMS
```

[Download](https://cli.github.com/manual/gh_release_download) only those files. [Verify-asset](https://cli.github.com/manual/gh_release_verify-asset) checks the checksum file against GitHub's signed record. Verify on another trusted computer if needed, transfer the pair securely and recheck the archive against the verified sums. Extract into a fresh folder and enter `correlia-0.1.0/tool/evaluation/bundle`. Use D2 on rootful Engine >=28.3.3 and Compose with BuildKit. No Git, mise, Dart, Flutter or Go on the host. Support Debian 12+, Ubuntu 24.04+, RHEL 9 and clones on both CPUs. A small host can load a private build from another machine the operator controls on the same CPU: `docker save -o correlia.tar correlia:0.1.0`, transfer privately, then `docker load -i correlia.tar`. Never distribute it.

Build the other verified version alongside the old before downtime. Follow `B/README.md:246-313`: pause senders, note revision and snapshot. For a plugin bump repair and drain pending raw and queued/delivering/dead plugin work before and after stopping Correlia. Stop all services. Back up the bundle folder including hidden files and both physical volumes with numeric owners. Transfer `.env` (without it mail can disappear), `.private/`, `ingest.yaml`, `nginx.conf` and `tls/` where present with modes and owners. Compare the site example. For a plugin bump update the version, revision and expected active snapshot. Reuse the production project, never `down -v` or prune. Start, verify mail, sign-in, incident, delivery and HTTPS, then resume senders. On failure stop, preserve the failed set and restore matching files and stopped volumes into empty destinations. Reuse the old tag or rebuild in a fresh extraction of its verified source. Never start old software against newer data.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Distribution | Source only | Compiled downloads | high | yes | user |
| S2 | Consent | Each publication, stable after part 7 | On merge | high | yes | user |
| S3 | Updates | Retain data and versions | Floating replacement | high | yes | user |
| S4 | Scope | Separate systemd | Native release now | medium | yes | user |
| D1 | Contents | Git archive and notices | Curated copy | medium | yes | agent, coordinator |
| D2 | Build | Compose, native checks | Host bootstrap, stage comparison | medium | yes | agent, comparison removal by user |
| D3 | CI | Three builds | Four or shared daemon | low | no | agent |
| D4 | Publication | CI call, immutable release | Second attestation | high | yes | agent, signature by user |
| D5 | Recovery | Signed sums and stopped set | In-place downgrade | medium | no | agent |

## Assumptions

- **A1:** The pinned Flutter web stage runs natively on hosted arm64. Engine files exist but no arm64 build ran here. Depends on it: D2-D3, tasks 2.2 onward. Task 2.1 proves it first.
- **A2:** GitHub honors export exclusions on the project's automatic snapshots. The changed attributes have not landed. Depends on it: publication only. The owner checks both archive formats before approval.

## Carried constraints

- **C1:** No compiled server downloads. Kind: invariant. Destination: spec: specs/workspace-tooling/spec.md → Requirement: Native Linux image proof
- **C2:** Only public versions are spent. Kind: invariant. Destination: spec: specs/source-releases/spec.md → Requirement: Publish a complete version once
- **C3:** Both installs build locally from one source, without project signing keys or automatic tags. Kind: invariant. Destination: ADR 0054
- **C4:** Restore matching data with old software. Kind: invariant. Destination: ADR 0054

## Diagrams (FULL)

### T1 Components

```mermaid
flowchart LR
  Dispatch --> CI --> Archive
  Archive --> NativeAndPair1 & Pair2 & Arm64
  NativeAndPair1 & Pair2 & Arm64 --> Gate
  Gate --> Owner --> Publisher
```

### T2 Release state

```mermaid
stateDiagram-v2
  Checked --> Approved: owner
  Approved --> Draft: upload
  Draft --> Public: publish once
  Draft --> Removed: confirmed private failure
  Public --> [*]: version spent
```

### T3 Concurrency

```mermaid
sequenceDiagram
  participant C as CI
  participant R as Runners
  participant G as GitHub
  par Same run
    C->>R: x86-64 jobs
  and
    C->>R: arm64 job
  end
  R-->>C: independent receipts
  C->>G: gate then wait for owner
  G->>G: publish checked files
```

### T4 Operator boundary

```mermaid
flowchart LR
  Download --> VerifySums --> CheckArchive --> Extract --> Build
  Build --> SetupOrTransfer --> Start
  Start -->|update fails| RestoreMatchedSet
```

## State & Ownership (FULL)

| State | Writer | Lifetime | Recovery | Authority |
|---|---|---|---|---|
| Version and pins | Reviewed PR | Commit | New PR | Git |
| Files and approval | Producer and owner respectively | One run | Fresh dispatch | Actions |
| Draft and public identity | Publisher | Until removed privately or permanent | Inspect outcome | GitHub Releases |
| Images and settings | Operator | Until retired | Rebuild and restore | Docker and bundle |
| Data | PostgreSQL and JetStream | Installation | Restore together | Named volumes |

## Failure & Visibility (FULL)

| Failure | Effect | Recovery | Retry | Visible to |
|---|---|---|---|---|
| Build, CI or approval | No publication | Fix and dispatch | Fresh run | Actions, owner |
| Upload | Possible private draft | Confirm never public, delete only draft, confirm no tag | New approval | Repository writers |
| Lost publication reply or failed verification | Could be public | Inspect tag and assets. Never delete or replace public files. | No blind retry | Owner |
| Migration or startup | Data may have changed | D5 stopped restore | Never downgrade in place | Operator |

## Resource Bounds (FULL)

Cold planning estimates, not measurements: four cores, 8 GiB RAM, 12-20 GiB free build space, 2-4 GiB downloads, 8-20 minutes x86-64 or 10-30 minutes arm64. Measure both during apply. The scratch context trial did not compile Correlia.

| Resource | Bound | At limit | Timeout | At 10x / 100x |
|---|---|---|---|---|
| One source pair | One day | Fresh approval | 10 min producer | Track growth, no compiled caches |
| Three CI builds | One per hosted job | Fail closed | 60 min combined, 45 min native | Runs queue |
| Release group | One active, one pending | Pending may be replaced | 15 min after approval | Serialize publications |
| Images and backups | Free disk | Stop update | Operator controlled | Budget each retained set |

[Main run 51785149549](https://github.com/sh1ny/correlia/actions/runs/51785149549) used 392 + 108 seconds preparing inputs, 575 + 663 for the two pairs and 116 + 104 for native proofs: 32.6 runner-minutes. Replace 8.3 minutes of prep with three estimated 5-9 minute hosted builds and one minute of packaging: about 40-52, **8-20 extra runner-minutes** per CI run. A release dispatch now costs one full CI run plus publication, not just two builds. Record actual times without a latency gate.

## Flow & State Gaps (FULL)

Queued releases check collisions again. Never move a tag. An expired artifact needs a new dispatch. GitHub locks assets and tag, not notes. A public release with immutability mistakenly disabled is still spent. Do not run both versions against the same volumes simultaneously.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why | Remove when |
|---|---|---|---|
| `E/build.sh` | Reduce | Git archives a commit but cannot check our version, notes and Compose tag agree. | One metadata source feeds all three |
| Dockerfile and `P/stage.sh` | Reuse | Compilers do not merge two native bundles or install both plugin pins. | One upstream build produces that layout |
| ELF, plugin and canary checks | Keep | Docker cannot tell which binaries, private paths or locks belong to Correlia. | Equivalent native checks cover them |
| Publishing shell | Short workflow | GitHub auto-creates missing environments and can reuse a tag. Check the real reviewer and collisions. | GitHub refuses both cases itself |
| Installer, update script, second signature, stage diff | No | Compose, existing setup, immutable releases and native tests cover the proposed contract. | Owner changes the scope |

## Risks / Trade-offs

The operator trusts GitHub, the builder and local administrators. The signature authenticates source, not a local image or workflow identity. Native tests exercise the final image but no longer compare every byte with a separate export.

## ADRs

- **In force:** 0014, 0045-0049, 0051 and 0052. 0051 superseded 0044.
- **To record during apply:** ADR 0054 (0053 went to `admin-only-dead-letters`). Update C3, C4 and the architecture index together. Preserve 0051's data and recovery rules.

## Open Questions

None. On 2026-12-26 the owner settled both recommendations and approved the build. Only GitHub's release signature is used, because it binds the tag, commit and both files. The file-by-file comparison goes, because both native jobs test the final runtime directly. The build approval covers up to 3,000 changed lines, planning files not counted. Tags, releases, settings changes and the merge each still need their own approval.
