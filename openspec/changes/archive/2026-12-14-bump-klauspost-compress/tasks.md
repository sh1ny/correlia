# Tasks

## Test map

No delta scenarios. The existing Go tests and Linux plugin tier cover the unchanged plugin behavior.

## 1. Patch the plugin dependency

- [x] 1.1 Pin `github.com/klauspost/compress` at `v1.20.2` in `plugins` and run `go mod tidy`. Compare read-only module lists before and after the bump, and run the existing Go tests and plugin tier.
- [x] 1.2 [evidence] Record the alert's affected and fixed versions, tracked module copies, the dependency-list difference, before-and-after package reachability, and test results → evidence/dependency-verification.md

## Workflow follow-up

- Run Claude pre-ship review. Open the PR into `main` and request Codex review.
- Watch Linux verification and reviews without merging. Archive on the PR branch before reporting the change ready.
