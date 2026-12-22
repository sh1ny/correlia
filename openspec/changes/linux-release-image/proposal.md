# Proposal

## Why

M10 foundations change 2, `production-packaging`, needs a Linux image that signs people in and delivers alerts on x86-64 and arm64 without running as root. This first pull request advances the owner install check and the plugin integrity check. Judge the owner check at lane close because it needs both finished install methods and the later backup guide.

## What Changes

- Build an unpublished image for each Linux CPU from one checkout. Include the server, native libraries, migrations, console and the installed `output-nats` plugin. Use the same two-platform lockfile in both images.
- Run each candidate as a fixed non-root user on its own CPU in the isolated evaluation check. Prove an emailed sign-in, a real Argon2 hash and a delivery to JetStream with a read-only root and writable temporary storage.
- First run the server and Argon2id on real arm64. Require both native jobs in `Linux verification` through the existing gate. Keep the existing evaluation bundle, its flat plugin and both Docker version checks working. Do not change sign-in, the console policy, production mode or existing installations.
- Keep runtime secrets out of build inputs and outputs. Protect against a remote network peer and limit the files a compromised service can write. People with machine, database, config or secret access and compromised builders or GitHub accounts are outside the threat model.

## Capabilities

### New Capabilities

- `linux-image`: packaged Linux runtime, installed plugin identity and non-root execution.

### Modified Capabilities

- `workspace-tooling`: require native image proof on both Linux CPUs as part of the isolated evaluation packaging check.

## Impact

Add build and test files under `tool/packaging/`, a mise task and two read-only native jobs. Extend the existing evaluation build workflow and `tool/test/ci_workflow_test.dart`. Use the existing evaluation network and test-owned PostgreSQL 16 and JetStream instances. Do not introduce a database change, background service or public download. The production configuration, mail transport, upgrade checks, Compose replacement, outbound routes, systemd install and release workflow are separate changes. No remote browser, inbound TLS, replicas, Helm, metrics, tracing, backup guide, sign-in stall fix, package manager or plugin signatures here.

Estimate: 13 tasks in five groups, one new and one changed spec. Allow 800 code and operator instruction lines, 1,520 test lines, no tracked generated files and 420 planning lines. About 155 kB and 64,000 review tokens in total. The coordinator runs the independent FULL design review before the task list becomes active. This proposal is not build or release approval.

## Decision Making

DECISION_MAKING: important
- **Source:** setting

### S1: Linux targets and image contents

- **Choice:** Package the server, console and ADR 0045 layout for x86-64 and arm64 under one non-root identity.
- **Rejected:** An x86-64-only flat plugin image cannot serve the other supported CPU or pin both executables.
- **Reversal cost:** high
- **Important:** yes, binds the supported platforms and package boundary.
- **Chosen by:** user

### S2: No publication or production access

- **Choice:** Keep the candidate private to local builds and CI. Do not enable production console access before `signed-in-console-access` merges. Publishing requires separate owner approval.
- **Rejected:** Switching the pilot to production now would leave it without a working console or require opening it before authorization lands.
- **Reversal cost:** high
- **Important:** yes, changes who could use or download the service.
- **Chosen by:** user

### S3: Exercise the candidate beside the existing bundle

- **Choice:** Add a candidate run to the evaluation packaging check. Leave the existing build and its callers alone until the replacement includes an upgrade path.
- **Rejected:** Changing the existing image first would break its flat hash check and file ownership assumptions.
- **Reversal cost:** low
- **Important:** no, this separates internal build work without changing the shipped installation.
- **Chosen by:** agent
