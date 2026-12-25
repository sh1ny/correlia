# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | `.github/workflows/ci.yml:186-221` joins four consumers. Add one publisher. |
| T2 State | Yes | `tool/evaluation/bundle/README.md:246-265` couples two volumes to one folder. A public release also outlives its run. |
| T3 Concurrency | Yes | `.github/workflows/ci.yml:190-217` runs both pairs and CPUs independently. Dispatches can overlap. |
| T4 Boundaries | Yes | `tool/evaluation/build.sh:26-40` hands an image to Compose. Replace that file contract. |
| T5 Volume | Yes | `tool/packaging/check.py:201-223` reads each layer. Local versions and backups accumulate. |
| T6 Risk | Yes | `docs/adr/0051-production-compose-stack.md:29-38` rules out a logical restore. A public version cannot be taken back. |

TIER: FULL

## Context

See [scope](proposal.md). Baseline: `86145075` (#169). `P` means `tool/packaging`, `E` means `tool/evaluation`, `B` means `tool/evaluation/bundle` and `W` means `.github/workflows`. These differences from the brief and earlier seven-part plan affect packaging:

| Earlier assumption | What to use now |
|---|---|
| Flat plugin, one CPU, install on the host | #149 builds both CPU trees on x86-64, merges the two Dart bundles and installs both plugin executables once under 10001 (`P/stage.sh:44-72`, `P/plugins.Dockerfile:2-13`). Keep the lock and native proofs, change where they build. |
| Remote STARTTLS only on 587, late code usable | #150 uses implicit TLS on 465 and STARTTLS on every other remote port. The 15-second wait can expire before delivery. A late code after failure is unusable (`docs/sign-in.md:13-27`). |
| Production refused, peer address protects calls | #161 follows signed-in console access. Only the container overrides loopback. Keep the socket override, POST and Origin checks, session and role checks, including on maintenance (`docs/adr/0049-local-production-listeners.md:18-47`, `B/README.md:220-244`). |
| Move an evaluation, convert its credentials and format, drain once | #164 creates `correlia-production` empty. No conversion. Keep its volumes and private files from 0.1.0 onward. Drain only on a plugin version change, twice, and use `psql` in PostgreSQL, not the app (`B/README.md:5-15,294-313`). |
| Offline stack, socket relays, host lists or a forwarder | The default bridge has ordinary outbound NAT, direct DNS, PostgreSQL 16 and JetStream. No extra published ports or restart policy. The 900 MiB stream drops oldest. Select demo or SMTP independently (`docs/adr/0051-production-compose-stack.md:18-27,40-54`). |
| Inline HTTPS sample, public config, per-start flags or Caddy | #169 already covers #148. Four calls per API, a supplied session can cause a short prior lookup, and an ordinary reply promises no mail. Wait for the message. Stock nginx admits the listed network, including for config. Keep its safe paths, rate and burst, 443, Secure cookies, separate HTTPS file and saved `.env` choices (`docs/adr/0052-restricted-https-access.md:17-57`, `B/nginx.conf.example:5-52`). |
| Just one candidate download | `W/evaluation-build.yml:47-55,82-91` exposes **two** compiled downloads for seven and one days. `W/evaluation-verify.yml:43-60` loads one. `W/linux-image.yml:27-39` builds from the other. Replace both transfers. |
| Signed index, digest file, GHCR pulls, saved image or native downloads, stable before systemd | Owner correction: no compiled release of any kind. Attest source and its sums. The two installs share source. Part 7 must merge before 0.1.0. No second signing route through `openspec/specwright.yaml:202-217`. |
| Move HTTPS to foundations, evaluate an upgrade and run systemd here | HTTPS is already in foundations. Correct the signed-image claim only. Keep the M4 demo local, metrics private, systemd in part 7, the full restore drill in change 4 and Helm and replicas in the final pass. No evaluation upgrade. |

`README.md:32-34`, `docs/sign-in.md:242-253` and `mise.toml:131-141` still teach host packaging. Change all three. Leave the historical `docs/verification/m3-recorded-day/full-day:13-35` on its old project. #165 overlaps setup and the install guide. #170 overlaps HTTPS instructions and network checks. Do not change their policies. Reconcile `teams-and-team-scope` on roadmap, ADR number/index, workspace manifests and locks, migrations, `docs/sign-in.md`, CI gate tests and the sign-in/schema fixtures (`E/test/lifecycle_test.dart:75-85,166-170`). Keep its checks. Do not hard-code today's migration count into a new test.

## Decisions

D1, D2 and D4 are the coordinator's recommendations to show the owner with the build question. They do not record owner consent. No repository setting changes during planning or implementation.

### D1: What goes in the download

- **Choice:** Keep generated code, SQL and definitions with a BSD notice. Exclude both skill trees in `.gitattributes`. Ship an explicit build tree and a sibling install folder.
- **Rejected:** A full checkout includes SSPL skills and development fixtures. Regenerating schema on the operator's host would change tested inputs and require another toolchain.
- **Reversal cost:** high
- **Important:** yes, affects redistribution and later releases.
- **Chosen by:** agent (coordinator recommendation, pending owner confirmation)

Our reading, not legal advice: `LICENSE:1-9` covers Correlia. The server dependency is resolved by the builder, never copied from a package cache. `.agents/skills/UPSTREAM.json:7` and the two `skills/LICENSE.serverpod:1` files identify the SSPL material. Keep it with its licence in Git. Set `/.agents export-ignore` and `/.claude export-ignore` on the release commit for [Git archives](https://git-scm.com/docs/gitattributes#_creating_an_archive) and GitHub's automatic snapshots. A temporary attributes file against `86145075` removed both trees, retained all 2,265 other files and needed no changes to the build inputs in `pubspec.yaml:8-14` or `P/stage.sh:24-61`. No Docker trial ran. Check the hosted snapshot too. Only the named asset is the installable distribution.

The coordinator compared SQL blocks under `correlia_server/migrations` ignoring spacing. Every block shared with `serverpod` 4.1.0 also occurs in `serverpod_auth_core_server` or `serverpod_auth_idp_server` 4.1.0. Comparing parsed JSON recursively, preserving array order and ignoring object key order, all 125 distinct objects common to our 27 JSON files and the 24 server package files occur among the 63 auth package files. That includes all 15 server tables. No SSPL-only match found. Use the BSD copies as the source for that schema. Include their identical full BSD-3-Clause text and `Copyright 2025 The Serverpod authors` in `THIRD_PARTY_NOTICES`, including in automatic snapshots. Keep the font notices (`correlia_flutter/pubspec.yaml:72-82`). Reconsider on dependency changes, not a new schema publication gate.

Use a reviewed root `VERSION` (one canonical line, initially `0.1.0-rc.1`) and `changes/<version>.md` as that version's changelog, passed untouched as release notes. The release PR reviews upgrade, plugin and support changes. No changelog parser. Product version is independent of `plugins/output-nats/VERSION:1` and the development Flutter build number (`correlia_flutter/pubspec.yaml:1-20`). Pass the product version as the console build name. Restrict numeric components to canonical decimal, allow only `X.Y.Z` or `X.Y.Z-rc.N` with positive N, within Docker tag length. Until part 7, the publisher accepts only the literal rehearsal version. Part 7 removes that restriction by reviewed change, with `0.1.0` the first stable. No need to rehearse before stable. No release on version bump.

Repurpose `E/build.sh` as `mise run package:build` for maintainers only. Read one commit, never the dirty tree. Use `git -c tar.umask=0022 archive` with selected tracked paths, stage in a fresh directory, render `@CORRELIA_IMAGE@` and `image-reference` once as `correlia:<version>`, and write a tar with numeric owners, stable ordering, commit time and `gzip -n`. Developer snapshots use a distinct SHA-qualified image name. CI tests the release layout. Refuse existing destinations. `sha256sum` writes one basename. Upload the two files from a clean output directory, never a directory glob.

- `correlia-<version>/`: VERSION, licence, notices, reviewed changes and `bundle/` (the 13 inputs in `E/build.sh:31-35` plus `image-reference`, executable modes intact). Keep `.env`, `.private`, live ingest, TLS and nginx files out.
- `src/`: `VERSION`, workspace pubspec and lock, six member pubspecs, client/server/console libraries, both server entry points, production config, schema, migrations, web and assets, Go modules and sums with helper, plugin, version, protocol and pinned digests, and only the Dockerfile and its build inputs under `P`. Use tracked path and file-type allowlists, not whole `tool` or `test` directories. Reject links, unexpected executables, archives, native binaries and private paths in selected source. No package cache, generated build outputs, test keys, `.git` or Git-dependent version lookup inside the context. Part 7 can add its files and export the staged folder without another release format.

### D2: One native build

- **Choice:** In `bundle/`, run `docker compose build correlia`, then `./setup`, save mail and optional HTTPS settings and run `docker compose up -d --wait`. Use only the Dockerfile in `P`. No changes to the setup boundary.
- **Rejected:** A wrapper that installs mise and cross-builds on the host excludes arm64 builders and leaves a second way to make the image. Combining setup with image build would put credentials near the context.
- **Reversal cost:** medium
- **Important:** yes, changes the operator procedure.
- **Chosen by:** agent (coordinator recommendation, pending owner confirmation)

Add [build](https://docs.docker.com/compose/compose-file/build/) to `correlia` alone, context `../src`, dockerfile `tool/packaging/Dockerfile`. Both it and `stream-init` use the same rendered local tag and `pull_policy: never` (`B/compose.yaml:3-7,54-62`). Only [explicit build](https://docs.docker.com/reference/cli/docker/compose/build/) is the documented first step. `B/setup:16-23` checks Engine and image before touching secrets. Correct its hint. Do not promise that arbitrary `up` cannot build when the service declares `build`. Use `--no-build` for missing-image and prebuilt fixtures. Keep rootful Linux Engine >=28.3.3, Compose with BuildKit, standard Linux shell tools, Debian 12+, Ubuntu 24.04+ and RHEL 9 and clones, both CPUs. No host Git, SDKs, Go, emulation or registry account. Verification needs GitHub CLI access and GNU checksum/tar tools.

1. Pin builder and runtime bases to reviewed multi-platform digests with both native manifests. Start with `P/Dockerfile:2-5`. Retain the Compose dependency pins (`B/compose.yaml:17-20,36-39` and overlays). Pin the Dockerfile frontend if external. Use native `TARGETARCH`, reject other targets. Put the checked input versions beside the Dockerfile. Use `mise.toml:12-14` for comparison at tool bumps, not to bootstrap the operator.
2. [Flutter's Linux index](https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json) listed only x64 for 3.47.9. Use the same [Flutter](https://docs.flutter.dev/install/manual) tree on both: fetch the tag inside the builder and verify commit `c197ca5199e9ee5661e865596c9c07294dfab51c` before execution. Retain its own Git metadata there. The [bootstrap](https://github.com/flutter/flutter/blob/c197ca5199e9ee5661e865596c9c07294dfab51c/bin/internal/update_dart_sdk.sh) supports arm64. Use its [bundled Dart](https://dart.dev/get-dart) 3.13.7. Engine `89c39edfdfae2949f6806e4a315c0c08522238b7` served both SDK zips, the web SDK and arm64 engine tools at planning time. That is not proof of a working arm64 build.
3. Record per-CPU SHA-256 values for SDK and engine inputs. Verify the SDK archive before bootstrap and check the web/tool cache after precache against a reviewed manifest before product compilation. Run `flutter pub get --enforce-lockfile`, retain `--no-pub --no-web-resources-cdn` and the built loopback config (`P/stage.sh:27-35`). Pin hook-supplied native assets with the locked packages' checksums or explicit per-CPU hashes where absent. Verify lockfiles did not drift. Never silently refresh on mismatch. Use the [official Go 1.27.3 checksums](https://go.dev/dl/?mode=json&include=all), `GOTOOLCHAIN=local`, both modules' sums, `go mod verify` and existing readonly, static, trimmed, VCS-free flags (`P/stage.sh:41-43,60-61`). No floating SDK downloads. Debian `apt` metadata, transitive OS updates, TLS roots, package availability, builder versions, timestamps and local image IDs can differ. This is not an offline build or a claim of identical image bytes.
4. Reduce `P/stage.sh` to in-builder assembly. Build native `main`, `correlia_plugins`, helper and all their libraries. Still reject different libraries of the same name (`P/stage.sh:47-59`). Cross-compile **only** the two static Go plugin files. Fold `P/plugins.Dockerfile:2-13` into one native install stage. Install both together as 10001 and verify them there. Pin both plugin hashes in the release source, compare them before install, and retain ADR 0045 paths, modes and format 3. Never change bytes under a released plugin version (`P/README.md:21-23`). On a change bump the plugin and example, record the drain in the notes. Compare both native lock hashes as well.
5. Keep a `staged` export and a last runtime stage with the original user, password link, entry point and migrations (`P/Dockerfile:6-15`). Remove the host tar build, `plugins.Dockerfile`, `package:candidate` and `package:candidate:check`. Make `P/image.sh` an inspection command only. In CI export the cached `staged` target locally with BuildKit, save the actual Compose image locally to inspect, never reload or upload it. Use the containerd store, disable Docker provenance on this local image, and adapt `P/check.py:141-161,181-261` to its saved layout. Require one runnable manifest for this CPU and compare config ID to the local image. Keep scans of config, history and every decompressed layer against staged files, ownership and canaries. Clean scratch on exit. No second image builder.

### D3: Build where tests run

- **Choice:** One source producer, three independent jobs. Run native x86-64 and the first Engine pair serially on one runner, the other pair and arm64 separately. Release dispatch runs the same native checks, not a new test implementation.
- **Rejected:** Four builds buy no extra CPU or Engine coverage. Two require changing Docker under a used daemon between pairs, losing isolation. Encryption or short retention still hands out compiled bytes or adds keys.
- **Reversal cost:** low
- **Important:** no, keeps all proofs and changes only runner assignment.
- **Chosen by:** agent

Turn `W/evaluation-build.yml` into the source producer. Keep full action SHAs, no persisted checkout credentials or secrets. Transfer only the two source files, by this run's artifact ID for one day, with expected file hashes as separate job outputs. Use the same producer on dispatch. If the artifact expires, dispatch again. Source in Actions is test input, not a release. Retire both old upload names and any server build-cache export or build-record upload. Let historical downloads expire, do not rerun old packaging workflows. No deletion of old artifacts here.

Use one reusable consumer workflow in place of `W/linux-image.yml` and `W/evaluation-verify.yml`, with explicit calls, not shared matrix outputs. Assert actual CPU and Engine/Compose (`W/ci.yml:190-217`). Verify both file hashes before untarring beneath `$RUNNER_TEMP` outside any checkout. Check no parent `.git` and no checkout bind. The harness can come from the same SHA, never product files. Run the operator command in the extracted bundle. Keep the archive unchanged. Run the actual isolation, browser, SMTP, HTTPS, restart and delivery suites on both Engine pairs. Run `P/test/native_image.py:183-357` on native hosted Ubuntu 24.04 and 24.04-arm, using real PostgreSQL, JetStream, mail, wrong and correct Argon2id codes and both binds. Give each suite its own project and wait for cleanup before reusing ports. Adapt `E/test/install.dart:150-169` and `P/test/native_image.py:55-68` to preserve modes and reference the unpacked source, not a re-rendered checkout. Use unique local names in concurrent development trials.

Preserve `Linux verification` and its result **and** positive receipt checks for every existing proof (`W/ci.yml:218-274`). Require distinct native and pair outputs even on the shared runner. Compare the archive and lock digests only after both native proofs. Keep all nonpackaging jobs. Record CPU, versions and hashes, never private data. The release dispatch reruns both native jobs on one fresh archive. Its exact main push must already have passed both Docker pairs.

### D4: Publish the approved files once

- **Choice:** One manual `W/release.yml`, one protected `release` environment and a private draft. Publish it only after GitHub confirms the uploaded set. Only a public version is spent.
- **Rejected:** Creating the public tag first can strand a version on upload failure. Automatic tagging on merge cannot bind owner approval to the two tested files.
- **Reversal cost:** high
- **Important:** yes, binds publication rights and recovery.
- **Chosen by:** agent (coordinator recommendation, pending owner confirmation)

Owner setup, **before first use**, not a task to change GitHub here: enable [immutable releases](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases), configure the [environment](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments) for branch `main` only, no tags, `sh1ny` sole required reviewer, no admin bypass, self-review allowed so the owner can start and approve. Check settings again before approving. The [immutability query](https://docs.github.com/en/rest/repos/repos#check-if-immutable-releases-are-enabled-for-a-repository) needs admin read. Do not grant the workflow an admin token. Protect `main` and restrict release tag creation to the intended path. No new key, app, repository secret or signer service.

1. No dispatch inputs, checkout at `github.sha`. Reject a different event, repo, ref, rerun attempt or head. Use a single repository release concurrency group, no cancellation in progress. Never take the newest green check by name. `gh api` queries `ci.yml` push runs for this SHA and branch, takes the latest attempt, requires completed success and its actual `Linux verification` job. Fail on missing evidence, ambiguity or API errors. [Run 51835866554](https://github.com/sh1ny/correlia/actions/runs/51835866554) at `86145075` failed the 29.6 pair and the gate. That commit would not qualify, even though its PR merged.
2. Before approval check tags and all visible releases, including drafts by exact name when authorized. Never reuse an existing tag. Readers have only contents/actions read. After both native successes the read-only summary displays full SHA, VERSION, reviewed changes link, archive basename and both file SHA-256 values, source artifact ID and CPU evidence. Owner compares them before approving this run. A timeout, rejection or expired artifact requires fresh checks and approval.
3. Only the `publish` job uses `environment: release`, `contents: write`, `actions: read`, `id-token: write` and `attestations: write`. No package or registry permission. Before any mutation require [this run's review](https://docs.github.com/en/rest/actions/workflow-runs#get-the-review-history-for-a-workflow-run) for that environment by `sh1ny` (an absent environment can be auto-created unprotected). Repeat the head, main proof, version and collision checks with draft visibility. Download just the approved ID. Compare both independent file hashes and exact names and validate the one checksum entry. Never rebuild, source or execute the download in the publisher.
4. Use [actions/attest](https://github.com/actions/attest) v4 pinned to a full SHA, `subject-path` for both files, no registry or storage record. Verify both attestations. A signature is not publication. Use [GitHub Releases](https://docs.github.com/en/rest/releases/releases) via `gh api`, `draft:true`, `tag_name:v<version>`, `target_commitish:<full SHA>`, notes from the checked commit, prerelease and `make_latest:false` for an RC. Do not push a tag separately. Upload by returned draft ID without clobber. Read it back and require draft state, target, version, prerelease flag, exactly two expected uploaded names, sizes and `sha256:` digests. Recheck head, tag absence and main proof just before the single PATCH setting `draft:false`. Confirm tag target, asset digests and immutability. GitHub locks the tag and assets, not editable notes. A later main push cannot retarget the explicit SHA.
5. Keep failure handling manual. On a lost response inspect by ID, tag and asset digests. A complete public release is final even if the run failed. Never delete or replace it. A private draft is visible to writers. Only after confirming it never went public may the owner delete that draft by ID, confirm no tag exists and dispatch anew for the same version. Never delete a tag. Stop on uncertainty. Queued runs recheck state. No process assumes that GitHub draft, tag and network operations form one transaction.

### D5: Verify and switch folders

- **Choice:** Use GitHub CLI and GNU tools before extraction. Keep the old source, image, folder and matching stopped backup until recovery is proven.
- **Rejected:** A checksum from the same mirror cannot prove membership. Switching back only the app cannot undo schema changes.
- **Reversal cost:** medium
- **Important:** no, applies S3 and the existing physical restore rule.
- **Chosen by:** agent

Publish the verification commands in the main README, not only inside the download. Select an explicit tag and repo `sh1ny/correlia`, verify the [immutable release and each asset](https://docs.github.com/en/code-security/how-tos/secure-your-supply-chain/secure-your-dependencies/verify-release-integrity) with `gh release verify` and `gh release verify-asset`, resolve the verified tag to its full commit, then check **each** file with [gh attestation verify](https://cli.github.com/manual/gh_attestation_verify) `-R sh1ny/correlia --signer-workflow sh1ny/correlia/.github/workflows/release.yml --source-ref refs/heads/main --source-digest <commit> --deny-self-hosted-runners`. Require the exact single basename and `sha256sum --strict -c SHA256SUMS`. Stop on any failure. Only then extract to a fresh folder. Automatic zip/tar snapshots lack the prepared bundle and asset proof. No install script in the trust path.

Build the new version alongside the old before downtime. Follow `B/README.md:294-313`: pause senders, record revision and snapshot. For a plugin bump repair/replay, check pending raw and queued/delivering/dead plugin work both before and after stopping Correlia. If not zero, resume the old version and finish it. Stop everything. Extend `B/README.md:246-289` to back up the **whole version root**, including hidden files and sibling source, plus both stopped physical volumes with numeric owners. Keep verified downloads outside it. Transfer `.private/`, `ingest.yaml`, `.env`, `nginx.conf`, `tls/` where present with owner and modes intact. Compare the new site example and apply any plugin bump with the next revision and expected active snapshot. Never rerun setup to replace credentials. Keep project identity, never `down -v`, never prune. Start from the new bundle, check mail, sign-in, existing incident, new delivery and HTTPS before resuming senders. On failure stop, preserve the failed set, restore the matching pre-update set into empty destinations, reuse the old tag or rebuild that verified version, start and check again. A restore discards later writes. Do not promise downgrade compatibility.

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Distribution | Source only | Compiled downloads | high | yes | user |
| S2 | Consent | Each publication, stable after part 7 | On merge | high | yes | user |
| S3 | Updates | Retain data and versions | Floating replacement | high | yes | user |
| S4 | Scope | Separate systemd | Native release now | medium | yes | user |
| D1 | Contents | BSD notice and export exclusions | Full checkout | high | yes | agent, coordinator |
| D2 | Build | Compose then existing setup | Host bootstrap | medium | yes | agent, coordinator |
| D3 | CI | Three local builds | Four or shared daemon | low | no | agent |
| D4 | Publication | Owner gate and immutable draft promotion | Tag first | high | yes | agent, coordinator |
| D5 | Recovery | Verify files, restore a matched set | In-place downgrade | medium | no | agent |

## Assumptions

- **A1:** Both CPUs can bootstrap the pinned Flutter cache and native hooks, build within hosted runner space and emit matching Go pins. Availability alone cannot prove this. No trial before build approval. Depends on it: D2, D3, tasks 2.2-3.3.
- **A2:** Both supported Docker pairs can inspect a single runnable saved manifest and export the staged target from the same local build cache. Not checked without the new Dockerfile. Depends on it: D2 and task 2.3.
- **A3:** GitHub honors export exclusions on the project's automatic source archives. Local Git passed, but the attributes have not landed. Depends on it: publication only, not implementation. Task 4.3 puts a hosted check in the owner's preflight. Existing snapshots do not change retroactively.

## Carried constraints

- **C1:** No compiled server in releases or Actions downloads. Kind: invariant. Destination: spec: specs/workspace-tooling/spec.md → Requirement: Native Linux image proof
- **C2:** Approval covers one immutable public version, not a failed private draft. Kind: invariant. Destination: spec: specs/source-releases/spec.md → Requirement: Publish a complete version once
- **C3:** Both installs build locally from one source tree. No project signing key or automatic tag. Kind: invariant. Destination: ADR 0053
- **C4:** A return to older software requires matching files and data. Kind: invariant. Destination: spec: specs/evaluation-packaging/spec.md → Requirement: Keep the install identity stable

## Diagrams (FULL)

### T1 Components

```mermaid
flowchart LR
  G[Reviewed SHA] --> A[Source and sums]
  A --> X[x86 native and pair 1]
  A --> Y[x86 pair 2]
  A --> Z[arm64 native]
  X & Y & Z --> C[Linux verification]
  C --> D[Manual run at SHA]
  D --> R[Fresh archive and two native proofs]
  R --> O[Owner] --> P[Publisher]
```

### T2 Release state

```mermaid
stateDiagram-v2
  [*] --> Checked
  Checked --> Approved: owner
  Approved --> Draft: signed files
  Draft --> Public: complete and verified
  Draft --> Unknown: lost response
  Unknown --> Public: confirmed
  Unknown --> Draft: confirmed private
  Draft --> [*]: owner deletes unpublished draft
  Public --> [*]: version spent
```

### T3 Concurrent proof and approval

```mermaid
sequenceDiagram
  participant W as Dispatch
  participant N as Native runners
  participant O as Owner
  participant G as GitHub
  par Same artifact ID
    W->>N: x86-64
  and
    W->>N: arm64
  end
  N-->>W: results, archive hashes, lock hashes
  W->>O: SHA, version, both file hashes
  O->>G: approve this run
  W->>G: recheck state, sign and stage
  G-->>W: draft ID and digests
  W->>G: publish that ID once
```

### T4 Operator boundary

```mermaid
flowchart TD
  A[Two named assets] --> B{Member, signer, SHA and sums match?}
  B -->|no| S[Stop]
  B -->|yes| C[Extract beside old folder and build]
  C --> D{Existing production?}
  D -->|no| E[Setup and select mail]
  D -->|yes| F[Pause, drain if needed, stop, back up and transfer choices]
  E & F --> G[Start and check delivery]
  G -->|update failed| H[Restore matched old set]
```

## State & Ownership (FULL)

| State | Owner (sole writer) | Lifetime | Invalidation / rebuild | Authoritative copy |
|---|---|---|---|---|
| Version, changes, pins | Reviewed PR | Commit | New PR | Git |
| Archive and sums | Producer | One day in Actions | New dispatch | Run ID and artifact ID |
| Proofs and approval | Each runner, then owner for consent | One attempt | Never replay | Actions results and review history |
| Draft and assets | Publisher | Until published or owner removes failed draft | Reconcile by ID | Releases API |
| Public version | GitHub | Permanent identity | New version only | Immutable tag and assets |
| Local images and choices | Operator | Until retired | Build from checked source | Version root, local Docker store |
| Data | PostgreSQL and JetStream respectively | Installation | Restore together while stopped | Named volumes |

## Failure & Visibility (FULL)

| Component | Fails / dies mid-operation | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Fetch, build or check | No proof, old service intact | Fix input or space, build again | Yes before switching | Operator or CI log |
| Gate or reviewer | No publish job or no write | New run after correction | Fresh approval only | Actions summary |
| Attestation or upload | Signature may exist, incomplete private draft | Inspect actual state, remove only confirmed draft | No blind retry | Owner via run and draft ID |
| Final request | Could already be public | Resolve tag and verify assets | Never replay | Owner via Releases API |
| Startup or migration | Services stopped or data changed | Restore stopped set per D5 | Not on upgraded data | Operator via Compose and delivery check |

## Resource Bounds (FULL)

Estimates, not measurements: a cold native build on four cores and a good link may take 8-20 minutes x86-64 or 10-30 minutes arm64. Allow 8 GiB RAM (peak estimate 4-7 GiB), 12-20 GiB free build space and 2-4 GiB downloads per CPU, plus service data and backup space. The two Dart SDK zips alone are about 237 and 239 MB respectively, one per CPU. Measure a cold run per CPU during apply, record cores, elapsed time, memory high water, peak disk, transfer and final image size. Report observed runners, not minimum hardware. Stop if a standard runner cannot fit the build.

| Queue / buffer / cache / transfer | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Source artifact | One pair per run, one day | Expired means dispatch again | 10 min producer | Track size. Exclude caches, never shard compiled output. |
| Native build and tests | Three hosted jobs, one build each | Job fails closed | 60 min combined, 45 min native | More runs queue. No shared Docker state. |
| Publication | One running dispatch, one pending under Actions concurrency | Pending run can be replaced | 15 min publisher after approval, artifact expiry still applies | Recheck every surviving attempt |
| Local cache, versions, volumes | Free disk, no automatic deletion | Build or backup fails, stop update | Operator controlled | Budget a full backup per retained set, retire manually |

### CI cost

[Successful main run 51785149549](https://github.com/sh1ny/correlia/actions/runs/51785149549) at `754caf09` used 392 + 108 seconds preparing inputs, 575 + 663 on the two pairs and 116 + 104 on native tests: 32.6 runner-minutes. The newer failed run at `86145075` used 203 + 121, 881 + 887 and 133 + 121 seconds: 39.1 minutes. Do not present either as the measured new cost. Budget 5-9 minutes per hosted cold build if downloads are fast, plus one minute to package source. Against the successful run, subtract 8.3 minutes of old prep and add 16-28: about **40-52 runner-minutes, +8 to +20** per CI run before savings on transfer and setup. Against the newer run, about 50-62. Four builds would cost another 5-9 per run. A manual release adds about 16-25 minutes for two builds, native proofs, packaging and publication, excluding approval. Recount from actual CI steps. If cold times follow the slower operator estimate, bring the measured cost back before proceeding.

## Flow & State Gaps (FULL)

A successful PR, a stale green run and a newer failed main run are different evidence. Join by SHA, run, attempt and artifact ID. A cancelled sibling, absent digest, diverging lock, changed main or lost approval stops the join. A final ref check cannot lock `main` during the API request. Target the approved SHA explicitly. A draft can survive cancellation. Public attestations may outlive that draft, so release membership matters. Do not run two installations against the fixed project simultaneously. The old files alone do not back out a migration.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Why (harm nobody catches / expensive later) | Evidence that would change the call |
|---|---|---|---|
| Adapt `E/build.sh` | Reuse | Git selects tracked input but does not render the local tag, arrange sibling folders or check allowed paths. GNU tar and sha256sum handle bytes. | Compose no longer needs a rendered tag or curated tree |
| Dockerfile and reduced `P/stage.sh` | Reuse | BuildKit stages tools. Neither compiler merges two native bundles, compares library collisions or installs both plugin pins. Use the existing CLI. | A single upstream bundle includes both programs and installed plugin |
| `P/check.py` and local `P/image.sh` | Reuse | Docker validates blobs, not our required files, architecture, private modes, history or deleted-layer secrets. | Equivalent checks on the final local image without export |
| Release workflow with small `gh api` and `jq` steps | New | GitHub provides approvals, signatures and immutable assets. It does not join our main proof to two CPU receipts, enforce part 7 or compare the uploaded set with the approval. Exercise those steps against fixtures. | Native rules cover all four checks |
| Installer, update command, signing tool, registry mirror, version database | No | Compose, setup, GitHub CLI, protected releases and stopped physical backups already provide these operations. | A demonstrated operator failure not covered by them |

## Risks / Trade-offs

- Release trust ends at the checked source and pinned inputs. A compromised GitHub account, builder, database, config, secret store or server is outside scope. No defence against host administrators.
- A checkout built under the new tags must not replace an installed release. Use distinct development tags. Operators keep two versions and backups at their own disk cost.
- GitHub settings and live trust proofs need owner action. Local fixtures can prove refusal logic, not GitHub's actual signature or environment enforcement.

## ADRs

- **In force, constraining this change:** 0014, 0045, 0046, 0047, 0048, 0049, 0051 and 0052. 0051 superseded 0044.
- **To record during apply:** ADR 0053 or next free, update C3 and `openspec/architecture.md` index together. Replace only 0051's unpublished build assumption. Preserve plugin trust, service ownership, sign-in and network rules.

## Open Questions

For the owner with the build decision, as requested by the coordinator:

1. Keep generated migrations with the BSD notice and exclude the two skill trees? Recommend yes. The comparison found no server-only schema block or JSON object.
2. Keep the build separate from setup and mail selection? Recommend yes. One Docker command builds the image without handling secrets.
3. Enable immutable releases and the main-only owner gate before publishing, and allow reuse only after a confirmed private draft failure? Recommend yes. An incomplete upload need not consume 0.1.0.

These are recommendations, not approvals. The owner still approves each publication. For CI, recommend the three builds in D3. The extra estimated 8-20 runner-minutes remove public server downloads without changing Docker under a running job.
