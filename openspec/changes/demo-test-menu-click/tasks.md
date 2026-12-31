# Tasks

## Test map

No spec delta. Both Real Chrome tests use `signIn`. Only "signed viewer sees the four rows clear" reopens the menu.

## 1. Wait before aiming at the menu

- [ ] 1.1 Run the control in D1's throwaway comparison. Record the missed click and its measured position.
- [ ] 1.2 Implement D1 in `correlia_server/tool/demo/test/browser_enrichment_demo_test.dart` at both openings. Document C1 on `_Chrome.openMenu`. Keep every assertion and the existing guard. Mention runner rule 2 in the commit: wait for the event.
- [ ] 1.3 Finish the delayed comparison. In scratch, hold the edge short and fire the guard to check D1's message and hidden names during sign-in. Remove all instrumentation. From `correlia_server` run `mise exec -- dart test tool/demo/test/browser_enrichment_demo_test.dart` with headless Chrome. Require both real cases and all focused tests to pass.
