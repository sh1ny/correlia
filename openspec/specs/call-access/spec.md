# call-access Specification

## Purpose
Limit calls and live data to the people entitled to use them, including after a role change or removal.

## Requirements

### Requirement: Exact access list
Only the calls and data views below SHALL be available. Each protected call SHALL require a valid session and an active person with at least the listed role or rights, read from the server on this call before business work. Admin includes operator, operator includes viewer. No client claim, cached role, retired key or source credential SHALL substitute. A new endpoint, method, module, stream or data view SHALL grant nobody access until explicitly listed.
#### Scenario: AC1 Admitted calls
- **WHEN** a caller meets the minimum on a ready local development or test `api` or `all` process, or reaches such a production process locally or through the HTTPS site
- **THEN** the following calls reach their existing input and business rules:
  - Public: `codeSignIn.requestCode`, `codeSignIn.signIn`
  - Installer token: `firstAdmin.requestCode`, `firstAdmin.claim` (claim also requires the matching code)
  - Viewer: `me.get`, `serverpod_auth_core.status.signOutDevice`, `alertConsole.snapshot`, `alertConsole.feed`, `alertConsole.wakeUps` (stream), `incidentConsole.snapshot`, `incidentConsole.feed`, `incidentConsole.members`, `incidentConsole.refresh`, `incidentConsole.choices`, `incidentConsole.saveView`, `incidentConsole.removeView`
  - Viewer: live Alerts and live Incidents including expanded members, no private note text
  - Incident operator, which SHALL mean operator rights on every incident named in the call according to team-access, and always includes an installation admin: `incidentOperator.acknowledge`, `incidentOperator.unacknowledge`, `incidentOperator.close`, `incidentOperator.merge`, `incidentOperator.split`, `incidentOperator.link`, `incidentOperator.addNote`, `incidentOperator.listNotes`
  - Operator: `icinga2Stream.status`, `mappingPreview.preview`, `ruleSimulator.simulate`
  - Admin: `deadLetter.list`, `deadLetter.status`, `deadLetter.replay`, `deadLetter.replayBatch`, `people.invite`, `people.changeRole`, `people.remove`, `teams.create`, `teams.rename`, `teams.search`, `teams.listMembers`, `teams.setMember`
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
- **THEN** a protected anonymous read returns 401, a viewer without team roles can read but cannot act as an operator, and the unlisted call is still unavailable
- **AND** a valid admin can perform a listed administration call

#### Scenario: H16 Revoked live access
- **WHEN** a signed-in viewer has the live stream open through the HTTPS site and signs out on that device
- **THEN** access ends under the existing live authorization checks, the old session cannot reconnect or read protected data, and no new alert reaches that viewer after the server ends the subscription

#### Scenario: AC13 Team rights stop at the incident
- **WHEN** an installation viewer with Blue operator rights uses the same session for Blue, unassigned incidents, the three installation tools, the four queue calls and people management
- **THEN** the eight Blue calls can succeed, but the unassigned actions and notes, tool, queue and management calls remain refused
- **AND** an installation operator with Blue viewer rights can use installation tools and work unassigned incidents but cannot work Blue or read Blue notes

#### Scenario: AC15 Team administration is installation wide
- **WHEN** an anonymous person, viewer, installation operator, team operator, admin and demoted admin use each team method with valid and invalid business inputs
- **THEN** only the current admin reaches validation and obtains results or makes changes, without needing membership
- **AND** missing sessions give 401 and the other refusals give HTTP 400 with `notAdmin`, without disclosing the key, person or input error

#### Scenario: AC16 All calls and streams
- **WHEN** each protected method and stream receives requests without a session and from a viewer, operator, admin, outsider and people with conflicting roles, and each public method runs without a session and with a signed-in caller
- **THEN** each returns only the listed result or refusal and has only the allowed effects, including the empty wake-up and the caller's own sign-out
- **AND** an unlisted method or a change between streaming and unary grants no access

#### Scenario: AC17 No resource bypass
- **WHEN** an outsider attempts every scoped read and action on another team's work, then an admitted admin does so without any resource grants
- **THEN** hidden and missing targets give identical answers and no protected result, count, entry, paging signal or mutation escapes, even through a retry
- **AND** with normal grants a permitted caller can obtain the same work, and a readable incident still shows all its members

### Requirement: Changes take effect without another sign-in

The next protected call after a committed installation role change, team membership change or removal SHALL follow the new authority. Live subscriptions SHALL stop within 60 seconds of removal, revocation of that session or expiry, even without activity. A live subscription alone SHALL NOT extend an idle session.

#### Scenario: AC5 Same session
- **WHEN** a viewer with no teams becomes an operator and then a viewer again
- **THEN** the same session can use installation operator calls and work unassigned incidents only in the middle interval, and both lists remain available throughout

#### Scenario: AC6 Removal, sign-out or expiry
- **WHEN** a person with both lists open loses access, including during stream opening or a quiet period
- **THEN** the next call fails, a new stream cannot open and the server stops the affected subscriptions within one minute, with no later wake-up even on resume
- **AND** signing out one device leaves another valid device working, while removal ends both

#### Scenario: AC14 Same session after a team change
- **WHEN** a team membership change commits after an action passes its access check but before the action commits
- **THEN** the admitted action may finish and the next call uses the new rights, even on a different server with the same session
- **AND** a later grant applies to the next call without another sign-in

### Requirement: Admission does not grant every row

After normal admission the server SHALL apply team-access to `incidentConsole.snapshot`, `.members`, `.refresh`, `.feed`, `.choices`, `alertConsole.snapshot`, `alertConsole.feed` and stored inputs of `ruleSimulator.simulate`. Read the active person, installation role, memberships and data in one consistent view per read. Each subsequent request uses current rights. Keep the global data-free wake-up, session checks and admission for notes, actions, tools and queues unchanged.

#### Scenario: TR5 Same session across a grant change
- **WHEN** a read pauses after taking its database view and a second session removes membership, then grants it back after the next reads
- **THEN** the first reply uses only its original view, the intervening requests see no protected rows or counts and the later requests regain access without signing in again

#### Scenario: TR6 Refusing check
- **WHEN** the shared access check refuses all resources to an admitted admin
- **THEN** neither snapshot contains data or positive protected counts, both parent calls answer as for absence and no stored simulation, including a notice, returns evidence

#### Scenario: TR7 Separate roles
- **WHEN** an installation viewer operates Blue and an installation operator only views Red
- **THEN** both read their own team and public rows, neither reads the other team, only the latter can simulate and neither can use viewer rights to read private notes

#### Scenario: TR8 Active caller required
- **WHEN** an admitted caller becomes inactive before the protected database view
- **THEN** inactivity refuses the read without rows or counts

#### Scenario: LV1 One view per live read
- **WHEN** a team grant changes after either feed takes its view but before it returns, then the same session pulls again on another API process
- **THEN** the first page, projections, counts, paging signals and stamp agree with the old grants and the second with the new grants, even using a cursor obtained by an admin
- **AND** an inactive person at the start of the view receives no page or stamp

#### Scenario: LV2 No bypass for a live admin
- **WHEN** a signed-in admin pulls both feeds with a decision that refuses every resource, including notices, with activity below and above the watermark
- **THEN** no entries, current rows, updates, peer IDs or positive protected counts appear and both paging flags are false on both feeds
- **AND** ordinary controls for the same admin see the eligible activity, and an empty wake-up grants no access
