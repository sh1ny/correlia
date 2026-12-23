## Unreleased

- Breaking: `incidentOperator` and `deadLetter` need the session of a signed-in operator or admin.
  Machine credentials no longer work. Get a session with `codeSignIn.requestCode` and
  `codeSignIn.signIn`, and send its token through `authKeyProvider`. The methods and their
  arguments are the same. See `docs/sign-in.md` in the repository.
- Add the typed `deadLetter` endpoint for operator listing, replay and queue status.

## 1.0.0

- Initial version, created by Stagehand
