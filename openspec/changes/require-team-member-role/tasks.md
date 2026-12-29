# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| teams → Set a member's role | TM6 Set and clear | `correlia_server/test/db/teams_test.dart` | `TM6 Set and clear` | green |
| teams → Set a member's role | TM7 No implicit invitation | `correlia_server/test/db/teams_test.dart` | `TM7 No implicit invitation` | green |
| teams → Set a member's role | TM10 No accidental removal | `correlia_server/test/e2e/team_session_test.dart` | `the team example signs in, sends calls and always signs out` | red |
| teams → Set a member's role | TM11 Login before decoding, admin before business checks | `correlia_server/test/e2e/team_session_test.dart` | `the team example signs in, sends calls and always signs out` | red |
| teams → Set a member's role | TM12 Explicit removal in the admin example | `correlia_server/test/e2e/team_session_test.dart` | `the team example signs in, sends calls and always signs out` | red |

Draft only. The coordinator runs the review. Wait for the verdict and owner approval before apply. Paths below start in `correlia_server`.

## 1. Make removal explicit

- [ ] 1.1 Record C1 in ADR 0061 extending 0060 and link it in `../openspec/architecture.md`. Check the link and the five existing methods against AC1.
- [ ] 1.2 In `test/e2e/team_session_test.dart:72-112` replace the successful omission loop with TM10 and TM11 before removing Sam. Check each raw HTTP status, body and unchanged operator grant, including `rol`, null and `Remove`. Test TM12 with a real later `remove` line and fresh-session success. Keep sign-out and secret checks. Run this file and observe the old deletion and script failures before fixing each path.
- [ ] 1.3 Implement C1 per D1 in TeamsEndpoint and People. Run `mise run generate`. Change removal inputs in `test/db/teams_test.dart:234-235,269`, `test/db/people_test.dart:430-490` including the expected state, `test/load/incident_subscribed_test.dart:246` and `test/e2e/team_access_e2e_test.dart:554`. Analyze those callers and run both db files including TM6 and TM7. Keep the existing lock barriers.
- [ ] 1.4 Update `tool/team_session.py` and its diagnostic. Run the team session test through HTTP and mark TM10 to TM12 green. Rewrite the grant, removal, refusal and authorization guidance in `../docs/sign-in.md:176-231` and the note in `../changes/0.2.0.md:37`. Check both against the replies.

## 2. Verify access on the finished change

- [ ] 2.1 Run the affected team visibility case in `test/e2e/team_access_e2e_test.dart` and AC16 in `test/e2e/call_access_e2e_test.dart`. Confirm the same five admin methods, denied edits without effects and immediate loss of visibility after removal. Run strict change validation.

## Size

5 tasks, 2 groups, 1 modified spec. Estimate 25 code lines, 105 test lines, 12 generated lines, 40 documentation and ADR lines and about 230 planning lines. Count additions and deletions. Allow 40 kB of diff with context and about 15,000 review tokens including the plan and instructions.
