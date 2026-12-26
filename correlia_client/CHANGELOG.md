## Unreleased

- Breaking: `incidentOperator` needs the session of a signed-in operator or admin, and `deadLetter`
  needs the session of a signed-in admin.
  Machine credentials no longer work. Get a session with `codeSignIn.requestCode` and
  `codeSignIn.signIn`, and send its token through `authKeyProvider`. The methods and their
  arguments are the same. See `docs/sign-in.md` in the repository.
- `incidentOperator` answers `not_found` for an incident that does not exist, also when storage is
  full or the request reuses a saved key with different input. Those two cases gave
  `storage_capacity` and `idempotency_conflict` before.
- Add the typed `deadLetter` endpoint for listing failed work, replay and queue status.

## 1.0.0

- Initial version, created by Stagehand
