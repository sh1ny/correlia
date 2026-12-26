## MODIFIED Requirements

### Requirement: Exact access list
Only the calls and data views below SHALL be available. Each protected call SHALL require a valid session and an active person with at least the listed role, read from the server on this call before business work. Admin includes operator, operator includes viewer. No client claim, cached role, retired key or source credential SHALL substitute. A new endpoint, method, module, stream or data view SHALL grant nobody access until explicitly listed.
#### Scenario: AC1 Admitted calls
- **WHEN** a caller meets the minimum on a ready local development or test `api` or `all` process, or reaches such a production process locally or through the HTTPS site
- **THEN** the following calls reach their existing input and business rules:
  - Public: `codeSignIn.requestCode`, `codeSignIn.signIn`
  - Installer token: `firstAdmin.requestCode`, `firstAdmin.claim` (claim also requires the matching code)
  - Viewer: `me.get`, `serverpod_auth_core.status.signOutDevice`, `alertConsole.snapshot`, `alertConsole.feed`, `alertConsole.wakeUps` (stream), `incidentConsole.snapshot`, `incidentConsole.feed`, `incidentConsole.members`, `incidentConsole.refresh`
  - Viewer: live Alerts and live Incidents including expanded members, no private note text
  - Operator: `incidentOperator.acknowledge`, `incidentOperator.unacknowledge`, `incidentOperator.close`, `incidentOperator.merge`, `incidentOperator.split`, `incidentOperator.link`, `incidentOperator.addNote`, `incidentOperator.listNotes`
  - Operator: `icinga2Stream.status`, `mappingPreview.preview`, `ruleSimulator.simulate`
  - Admin: `deadLetter.list`, `deadLetter.status`, `deadLetter.replay`, `deadLetter.replayBatch`, `people.invite`, `people.changeRole`, `people.remove`
#### Scenario: AC2 Refused calls
- **WHEN** an anonymous or lower-role caller, including an operator calling any `deadLetter` method, asks for a protected method, opens the stream or follows a direct link to protected data
- **THEN** no protected result, notification or business effect follows, including for a syntactically valid request with a bad cursor, unknown source or invalid draft
- **AND** protected unary calls without a valid session return 401 on an otherwise eligible server
#### Scenario: AC3 Absent even for admins
- **WHEN** an admin requests an unlisted call or live view, including a new method beside a public one, through any supported dispatch form
- **THEN** it cannot run, return data or accept files
- **AND** this includes `serverpod_auth_core.status.isSignedIn`, `serverpod_auth_core.status.signOutAllDevices`, `serverpod_auth_core.userProfileInfo.get`, every identity provider, and `serverpod_cloud_storage.file`, `serverpod_cloud_storage.upload` and `serverpod_cloud_storage.temporaryFile`
#### Scenario: AC4 Installation boundary
- **WHEN** an otherwise qualified caller uses a worker, staging, an absent request context or a server still starting
- **THEN** the listed application calls and views are refused, with `server_starting` only for an otherwise eligible caller during startup
- **AND** development and test still reject a non-loopback peer, a nonlocal Host or a present Origin outside the local HTTP policy, regardless of forwarded headers or session validity
#### Scenario: LP5 Production request
- **WHEN** a request reaches a ready production `api` or `all` process
- **THEN** the listener and any configured HTTPS site limit network access, and peer, Host and forwarding headers neither confer authority nor impose the development checks
- **AND** a valid session can read according to AC1, while another Host without a session still gets 401 for a protected unary call

#### Scenario: H15 No privilege from the site
- **WHEN** an anonymous caller, a viewer and an admin use the HTTPS site with forwarding headers, including an unlisted call as admin
- **THEN** a protected anonymous read returns 401, a viewer can read but cannot act as an operator, and the unlisted call is still unavailable
- **AND** a valid admin can perform a listed administration call

#### Scenario: H16 Revoked live access
- **WHEN** a signed-in viewer has the live stream open through the HTTPS site and signs out on that device
- **THEN** access ends under the existing live authorization checks, the old session cannot reconnect or read protected data, and no new alert reaches that viewer after the server ends the subscription
