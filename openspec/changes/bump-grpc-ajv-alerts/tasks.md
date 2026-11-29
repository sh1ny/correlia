# Tasks

## Test map

No delta scenarios. The existing plugin interoperability tests and payload schema fixtures cover the unchanged contracts.

## 1. Patch affected dependency pins

- [ ] 1.1 Pin grpc-go `v1.83.2` and run `go mod tidy` in `plugins` and the Go fixture. Use `go list -mod=readonly -m` and `go mod edit -json` to check the resolved versions and unchanged D1 toolchain and generator pins. Run the NATS plugin's Go tests and compile the fixture packages with `go test -mod=readonly`.
- [ ] 1.2 Pin Ajv `8.20.0` in the manifest and regenerate the npm lockfile with lifecycle scripts disabled. Check the locked version and run `mise run check`, which installs the lockfile and checks the existing payload fixtures and generated contracts.
- [ ] 1.3 [evidence] Record GitHub's affected range and first patched version alongside the resolved version for every alert, and list the required dependency changes and checks run → evidence/dependency-verification.md

## Workflow follow-up

- Get the Claude pre-ship review, open a PR into `main`, and watch Linux verification, Codex and KintsugiReview.
- Archive on the PR branch, check the archive head and confirm which Dependabot alerts it covers. Leave the merge to the owner.
