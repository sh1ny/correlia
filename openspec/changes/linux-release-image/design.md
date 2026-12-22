# Design

## Triage

| Trigger | Applies? | Evidence |
|---|---|---|
| T1 Components | Yes | A staging job feeds two native builders. Each runs the server, plugin and private dependencies. |
| T2 State | Yes | A checked runtime tree and two results outlive their producing jobs. No new application state. |
| T3 Concurrency | Yes | The native jobs finish independently. The final gate must not accept one result twice. |
| T4 Boundaries | Yes | Linux binaries, an OCI image, the installed tree and a stored format 3 definition must agree. |
| T5 Volume | Yes | New migrations and web resources increase transfer size. |
| T6 Risk | Yes | Build inputs can contain secrets. A writable runtime or the wrong owner breaks the restrictions. |

TIER: FULL

## Context

The evaluation build checks for x86-64, copies migrations and schema, builds one Dart entry point and packages a flat plugin. The web build points at `127.0.0.1:18080` with local resources. See `tool/evaluation/build.sh:5-8`, `:30-37`, `:39-48` and `:55-57`. The runtime uses Debian, OpenSSL and a password link, and starts in development mode (`tool/evaluation/Dockerfile:1-8`). The helper checks a flat path and config hash (`tool/evaluation/helper/main.go:14-18,139-146`). Replacing those bytes in place would break that check.

The pilot keeps its old image and both Docker checks under ADR 0044 (`docs/adr/0044-local-container-evaluation.md:9-13`). Its private PostgreSQL namespace has no network interface beyond loopback. NATS and the app join it (`tool/evaluation/bundle/compose.yaml:33-37,68-73,95-99`). Only the evaluation packaging check may use those isolated services instead of embedded ones (`openspec/specs/workspace-tooling/spec.md:81-85,237-241`). Add the native proof to that check, not to the regular test tiers.

`plugins/output-nats/version.go:8-14` embeds `plugins/output-nats/VERSION:1`. ADR 0045 requires installation of every platform together, publication of the full map and a trusted path back to `/` (`docs/adr/0045-plugin-install-layout-lockfile-and-config-format-3.md:35-37,42-46,67-71`). The shipped evaluation config still supplies a flat digest (`tool/evaluation/bundle/ingest.example.yaml:10-18`). The plugin host creates a new temporary directory for each attempt and calls external tools (`correlia_server/lib/src/plugin/plugin_host.dart:843-851,901-904`).

Development and test are the only modes admitted by `correlia_server/lib/src/console/console_access_policy.dart:9-15`. The first-admin subsystem also depends on the mode (`correlia_server/lib/src/runtime/registry.dart:102-106`). A health check does not exercise hashing (`docs/adr/0046-people-roles-and-code-sign-in.md:43-44`). This change tests a development candidate, not an operator-ready production install.

## Decisions

### D1: Build both targets from one set of inputs

- **Choice:** On `ubuntu-24.04`, use the pinned mise toolchain and locked dependencies. Cross-build `bin/main.dart` and `bin/correlia_plugins.dart` for Dart targets `x64` and `arm64`. Stage the complete bundle libraries beside their executables. Fail on different bytes at the same library path. Name the CLI `bin/correlia-plugins`. Build the web client once with the evaluation URL and no resource CDN. Copy only tracked migration SQL, JSON and registry, schema SQL, the public development config and these outputs into fresh staging. Build the Go helper and static `output-nats` for each corresponding `GOARCH` with `CGO_ENABLED=0`, `-mod=readonly -trimpath -buildvcs=false`.
- **Rejected:** Two independent source builds need two Flutter toolchains and can disagree on the plugin inputs. One x64 staging job can supply both native builders without executing target Dart code on the wrong host.
- **Reversal cost:** low
- **Important:** no, this is internal build sequencing. No installed version or interface changes.
- **Chosen by:** agent

### D2: Install both plugins in one trusted tree

- **Choice:** Follow ADR 0045. Pass `--name output-nats`, its embedded version and both `--platform linux_amd64=...` and `--platform linux_arm64=...` to one `correlia-plugins install`. Use the x64 CLI in an isolated build stage. Copy sources under root-owned `/src`, not a path below `/tmp`. Run installation as the image user under `/opt/correlia/plugins`. Preserve 0700 directories and executable files and the 0600 canonical lock. Transfer this tree as a tar archive with modes intact. Both images receive the same tree. Set `CORRELIA_PLUGIN_DIR` to that directory. Include no flat alternative.
- **Rejected:** Combining independent one-platform installs by editing the JSON would bypass the installer and produce different pins for one version. A flat fallback would mask missing installed files.
- **Reversal cost:** high
- **Important:** yes, the owner requires the shared version and checksum contract in ADR 0045.
- **Chosen by:** user

### D3: Run a restricted candidate

- **Choice:** Use a fixed non-root UID and GID, a read-only root, read-only private inputs and a writable private `/tmp`. Set the image user and copy the installed subtree with matching numeric ownership. Keep the rest of `/opt/correlia` root-owned and readable. Run with init, no new privileges and all capabilities dropped. Mount `/tmp` as tmpfs with `mode=1777,nosuid,nodev,noexec`. Set the working directory to `/opt/correlia`. Include CA roots, OpenSSL 3, PostgreSQL client, coreutils and both Dart bundles' native assets. Point `config/passwords.yaml` to `/run/correlia/passwords.yaml`. Start `bin/main` in role `all` with migrations, passing the development mode explicitly in the isolated check.
- **Rejected:** Running as the checkout owner would give the same image different owners across installs. A writable image could hide an omitted scratch mount.
- **Reversal cost:** medium
- **Important:** yes, the requested image restrictions determine who can read private files and launch plugins.
- **Chosen by:** user

The proposed candidate uses `10001:10001`, the tested numeric pair. This is not a request to change any existing install's ownership. Confirm that number for shipped files before the Compose cutover.

### D4: Check the real image on its own CPU

- **Choice:** Use `ubuntu-24.04` and `ubuntu-24.04-arm` for native execution. Pin base and test service images by index digest. Check their raw descriptors for both Linux targets before building. Build each child locally with Buildx for the runner's CPU. Inspect the selected child and actual ELF headers, including the base shell, server, CLI, native libraries and both plugin files. Require a real sign-in and delivery under the restricted user.
- **Rejected:** An emulator or a manifest label alone cannot establish that the target runner loaded its own libraries and executed the intended bytes.
- **Reversal cost:** medium
- **Important:** yes, the request specifies native GitHub arm64 runners when available and both CPU targets. [GitHub lists both for public repositories](https://docs.github.com/en/actions/reference/runners/github-hosted-runners).
- **Chosen by:** user

### D5: Keep the old gate and add two named results

- **Choice:** Add a read-only staging job and two named calls to the same native workflow. Pass the same-run staged archive by artifact ID, with its digest, source SHA and plugin lock hash. Each job checks its own CPU against its expected target and verifies the archive before extraction. It emits its result only after the actual proof and cleanup. Extend the existing final job to require stage and both results by name and compare revision, target and lock digest. Keep the existing evaluation jobs. Use actions pinned by commit, no persisted checkout credentials, no secrets and only `contents: read`.
- **Rejected:** A single shared matrix output can conceal a missing CPU result. Two named calls let the existing final job identify exactly which prerequisite failed.
- **Reversal cost:** low
- **Important:** no, this reuses the required Linux check and does not change repository protection or add credentials.
- **Chosen by:** agent

### Decision summary

| # | Decision | Choice | Rejected | Reversal cost | Important | Chosen by |
|---|---|---|---|---|---|---|
| S1 | Image | Both Linux CPUs, non-root, installed plugin | Flat x64 only | high | yes | user |
| S2 | Access | Unpublished, no production access | Switch before sign-in | high | yes | user |
| S3 | Transition | Separate candidate check | Replace the pilot first | low | no | agent |
| D1 | Build | One cross-build stage | Separate source builds | low | no | agent |
| D2 | Identity | One two-platform install | Merge lockfiles or keep a fallback | high | yes | user |
| D3 | Execution | Fixed user, read-only root, writable scratch | Host UID or writable root | medium | yes | user |
| D4 | Proof | Native jobs with real workloads | Emulation or labels alone | medium | yes | user |
| D5 | Results | Two named calls in the existing gate | One shared output | low | no | agent |

## Assumptions

- **A1:** The current pinned tools produce both complete CLI bundles from x64. The December experiment reported both targets under emulation, not a repeatable build at this change's head. Depends on it: D1, tasks 1.2 and 1.3. Check both entry points and libraries first.
- **A2:** The standard native runners can run the packaged code, Docker and selected service images without emulation. Runner availability is documented, but no native arm64 run was part of the December checks. Depends on it: D4 and group 5. Check native execution and the selected index children before requiring the jobs. If unsupported, stop rather than substituting emulation.

## Carried constraints

- **C1:** The build must reject a mislabeled CPU and exclude private runtime files. Kind: invariant. Destination: spec: specs/linux-image/spec.md → Requirement: Complete native runtime
- **C2:** Both images pin exactly the same two plugin hashes. Kind: invariant. Destination: spec: specs/linux-image/spec.md → Requirement: One installed plugin identity
- **C3:** A ready response alone does not establish that the restricted service can create plugin scratch and deliver. Kind: invariant. Destination: spec: specs/linux-image/spec.md → Requirement: Restricted server execution
- **C4:** Require real mailed sign-in and delivery independently on each target. Kind: invariant. Destination: spec: specs/workspace-tooling/spec.md → Requirement: Native Linux image proof

## Diagrams (FULL)

T1. The builder produces one input for the two native jobs.

```mermaid
flowchart LR
  Source[One checkout] --> Stage[Build runtime and install plugins]
  Stage --> X[Native x86-64]
  Stage --> A[Native arm64]
  X --> Gate[Linux verification]
  A --> Gate
  Pilot[Existing evaluation checks] --> Gate
```

T2. Only a complete run can contribute a result.

```mermaid
stateDiagram-v2
  [*] --> Staging
  Staging --> CheckedInputs: both targets and lock verified
  CheckedInputs --> Running: digest and source match
  Running --> Proven: sign-in and delivery pass
  Proven --> Accepted: cleanup and both reports match
  Staging --> Failed: bad input
  CheckedInputs --> Failed: wrong archive
  Running --> Failed: workload fails
  Proven --> Failed: missing result or cleanup error
```

T3. The second job need not finish last.

```mermaid
sequenceDiagram
  participant S as Staging
  participant X as x86-64
  participant A as arm64
  participant G as Linux verification
  par Native x86-64
    S->>X: Archive identity
    X->>G: Checked result
  and Native arm64
    S->>A: Same archive identity
    A->>G: Checked result
  end
  G->>G: Require both and all previous checks
```

T4. The stored checksums must match the installed bytes.

```mermaid
flowchart LR
  Go[Two Go binaries] --> Install[Plugin CLI]
  Install --> Tree[One tree and lock]
  Tree --> Image[Native image]
  Config[Format 3 fixture] --> Image
  Image --> DB[(Both checksums in PostgreSQL)]
  DB --> Plugin[Local executable]
  Plugin --> Stream[JetStream]
```

## State & Ownership (FULL)

| State | Owner | Lifetime | Invalidation or rebuild | Authoritative copy |
|---|---|---|---|---|
| Source revision and plugin version | Checkout job | One run | New head starts a separate run | Checked-out SHA and plugin VERSION |
| Staged inputs | Staging job | Run and short artifact retention | Discard incomplete staging | Checked archive and digest |
| Installed plugin tree | Installer in staging | Candidate lifetime | Reinstall in a new tree, never patch | Canonical lock plus both binaries |
| Native image | One native builder per CPU | One check | Remove the owned image after use | Checked native manifest and layers |
| Fixture credentials and mail | Native test driver and its mailbox, each for its own files | One test | Destroy with fixture | Private mount and private mailbox |
| Stored definition and messages | Test PostgreSQL and JetStream respectively | One test | Remove owned volumes after service exits | Stored snapshot and retained stream |
| Native outcome | Corresponding native job | Current workflow run | No reuse across attempts | Successful step outputs for that job |

## Failure & Visibility (FULL)

| Component | Failure | Recovery | Retry safe? | Who finds out |
|---|---|---|---|---|
| Build and install | Missing library, unsafe source, incomplete target or collision | Discard scratch and fix the input | Fresh run only | Builder sees path and target |
| Transfer and Buildx | Missing artifact, wrong SHA, digest, platform or private canary | Refuse that input, never load or publish a rejected result | Fresh inputs only | CI names the failed stage, never the canary |
| Runtime | Wrong owner or unavailable scratch | Fail the run without loosening permissions | Fresh fixture | Native job names file kind or scratch |
| Database, mailbox or broker | No readiness, wrong proof or absent acknowledgement | Stop owned processes, collect sanitized stage and exit status | No automatic retry | Job and final gate name the failed CPU |
| Final gate | Partial, cancelled, stale or duplicate report | Reject this head | New run after correction | Required check names the prerequisite |

## Resource Bounds (FULL)

| Resource | Bound | At the bound | Timeout | At 10x / 100x |
|---|---|---|---|---|
| Build work | One checkout, two targets, two entry points each, one web build | Reject other targets | One generous job hang guard | Targets do not grow with input size |
| Plugin inputs | ADR 0045 limits of 256 MiB per executable and 64 KiB per lockfile, `docs/adr/0045-plugin-install-layout-lockfile-and-config-format-3.md:18-19,34-36` | Installer refuses | Same job guard | No second catalog or copy per request |
| Staged archive, layers and scans | One archive per run, runner disk and artifact limits, stream files in chunks | Fail on short read, quota or disk error, never skip a layer | Same job guard | Work scales with bytes, not in-memory archive size. At exhaustion fail before reporting |
| Native workload | One private stack per CPU, one admin, one bad and one correct code attempt for the login, one alert | Refuse extra or unrelated evidence | One outer hang guard per test | Fixed fixture, no load claims |
| Logs and reports | Record only the stage, target, result and public digests. Keep private captures local to the test | Fail on incomplete proof | Same job guard | No mailbox, secret or layer contents in reports |

## Flow & State Gaps (FULL)

Stage only allowlisted files. Put synthetic canaries outside the input list, including ignored local files. Inspect the actual staged context and the final OCI config, history and every decompressed layer. A deleted file in an earlier layer still fails. Use the existing scanning pattern in `tool/evaluation/test/image_proof.py:13-20,77-100` and extend it for the chosen OCI output. A failed stage must not upload a usable artifact. Tar the tree before transfer so executable bits and the private lock mode survive. Restore numeric ownership in the final image. Compare the inspected lock with the single staged lock, not two checksums computed from the same extracted file.

Use a new private evaluation fixture per native job. PostgreSQL owns a network namespace with no external network. Run JetStream, the private mailbox, the candidate and the probe in that namespace. No host relay, host socket, Docker port publication or host database connection. Mount only test inputs. Create passwords, peppers, source bearer and storage key in the fixture, never in the image. Prepare only the server's copy as the image user. Use the existing helper's stream setup for `CORRELIA_EVENTS` and both subject families (`tool/evaluation/helper/broker.go:13-18,29-34`). Supply a format 3 fixture with the installed version, an Alertmanager source and a one-alert rule. Do not send it through the flat preflight.

Check `/tmp` with a real directory creation under the runtime identity before treating the service as usable. Exercise a missing mount separately. Inspect actual UID, capabilities, no-new-privileges, mounts and write failures. Check the running plugin under the same UID. Verify a damaged copy separately, not by modifying a shared installation. The existing CLI reports mismatch without either digest (`openspec/specs/plugin-installation/spec.md:485-487`).

Wait for dependency health and server readiness. Fetch the console and its local assets. Read the installer proof privately from the development server's captured log (`correlia_server/lib/src/people/first_admin.dart:170-173`). Never forward that log to Actions. Claim the first admin with the test mailbox, then request a new ordinary code. Before consuming it, check only the Boolean result of an Argon2id prefix test on the matching challenge. The login request links to its hash through `challengeId` (`correlia_server/migrations/20261222021726623-people-and-sign-in/definition.sql:647-653,802-805,952-955`). Reject a definitely different code, use the delivered code and read the person with the session. Pass proofs in private request bodies, never command arguments. Do not require anonymous reads, so later sign-in enforcement can land independently.

Submit the source-authenticated alert. Match the retained event and incident to that alert, not an aggregate message count. Inspect the stored output map and compare both pins with the staged inputs. Wait for actual mail and broker events. Treat a hang guard as failure, not a negative result. Do not sleep or retry. Stop the app before the dependencies, wait for exits and remove only the run's named resources. A killed hosted runner loses its disposable VM. Local interruption leaves only the named run's resources for targeted cleanup.

The final check already requires both job status and verification outputs (`.github/workflows/ci.yml:194-198,218-230,239-241`). Preserve its `always()` behavior and the existing evaluation results. Do not let a shared artifact name, a skipped step or a report from another revision satisfy either target. No new lock, queue, retry loop or service.

## Mechanism Ledger (FULL)

| Mechanism | Built? | Reason | Evidence that would change the call |
|---|---|---|---|
| Staged allowlist and layer inspection | Yes | Runtime secrets can otherwise reach an image even after deletion in a later layer | Equivalent coverage in a shared packaging check |
| Single installation and native proof | Yes | A host-only lock changes the active config. Readiness does not prove a plugin launch or Argon2 | A change to the plugin or sign-in contract |
| Explicit scratch check in the test | Yes | A ready server may still have no writable directory for a plugin attempt | Server startup proves creation itself |
| Additional production startup guard | No | This pull request runs only the isolated candidate | Revisit when switching the shipped entry point |
| New installer, persistent build cache, retry or registry | No | Neither the current pilot nor the two native checks need one | An approved distribution change |

## Risks / Trade-offs

- An image label can disagree with its contents. Compare index children, executable machine types and the runner CPU. [Buildx raw inspection](https://docs.docker.com/reference/cli/docker/buildx/imagetools/inspect/) exposes the descriptors.
- The arm runner need not install Flutter. Build with the full pinned toolchain and doctor on x64. Use only native container and probe tools in the consumer jobs. Do not weaken the existing doctor or Docker pair checks.
- The pilot and candidate temporarily have different image layouts. Reuse the current public inputs and service probes. Remove the flat build path only in the change that proves the upgrade.

## ADRs

- **In force:** 0001 and 0002 for the `all` role and PostgreSQL, 0014 and 0044 for Linux and isolated packaging checks, 0045 for plugin installation and 0046 for sign-in. No existing evaluation or sign-in rule changes here.
- **To record during apply:** none. The later installation changes must record any replacement of ADR 0044 or the log-token rule in ADR 0046 before changing either contract.

## Open Questions

None for the candidate. The coordinator runs the independent design review. Its verdict and owner approval are still outstanding.
