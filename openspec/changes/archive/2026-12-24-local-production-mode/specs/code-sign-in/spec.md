# Spec Delta
## ADDED Requirements
### Requirement: Local production sign-in
Both ordinary code methods SHALL require POST in every mode before checking Origin. Production `api` and `all` processes SHALL run first-admin setup under the `people` rules. Workers SHALL NOT issue installer tokens. In production a present Origin on either method SHALL be one value in Serverpod `allowedOrigins` even without cookie mode. Native POSTs MAY omit Origin. Browser sessions SHALL use host-only HttpOnly cookies with SameSite=Lax and Path=/, with Secure off only for local HTTP.
#### Scenario: LP6 Claim across restarts
- **WHEN** an unclaimed production server restarts and the installer tries the old token, then the new one
- **THEN** the old token sends no mail and cannot claim, the new token and matching mailed code sign in one admin, and only the installer token may appear in the private log
- **AND** after another restart setup stays closed, no token appears and the same admin can sign in by email
#### Scenario: LP7 Reject an untrusted page
- **WHEN** a caller sends a wrong or duplicate Origin to `codeSignIn.requestCode` or `codeSignIn.signIn` in production, with or without the cookie marker
- **THEN** the call fails before code work, sends no mail, creates no session and leaves a valid code usable, even if the first of two values is allowed
- **AND** a request to either method that is not a POST is refused the same way, with or without an Origin
#### Scenario: LP8 Use the configured origin
- **WHEN** the installer replaces the allowed list and a caller requests and exchanges a code
- **THEN** only the replacement origin works for the page, the former origin fails, and a native client without Origin can still sign in
- **AND** a page without cookie mode cannot exchange a code even from the allowed origin
#### Scenario: LP9 Local browser session
- **WHEN** an invited person signs in from `http://127.0.0.1:18082` in cookie mode
- **THEN** the response grants credentialed access to that origin, sets the local cookie without Secure for at most seven days and exposes no usable session token in the body
- **AND** the cookie works for an incident read and live updates, a foreign origin fails on cookie calls and stream opening, and signing out this device invalidates the cookie
