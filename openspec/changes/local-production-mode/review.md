# Review
## Metadata
- **Round:** 1 of 2, 2026-12-24
- **Prior round:** none
- **Reviewer:** Claude Opus 5.6, independent review run by the coordinator.
- **Reviewed:** Plan `05f4fa9471`, main `ea2e6d72` and Serverpod 4.1.0. The reviewer tested a prototype from source, not a compiled candidate.
## Findings
### Critical (blocking)
**B1.** A browser can omit Origin on GET. Serverpod accepts URL arguments. The reviewer found that GET and HEAD could trigger mail and that five wrong guesses by GET prevented a valid POST exchange.
### Moderate
None.
### Suggestions
Apply POST across modes if no caller needs GET. Reuse existing tests, shorten LP2, consider the evaluation browser script for production and record the middleware alternative.
## Verdict
VERDICT: REVISE
## Required Changes
Require POST before the Origin check on both ordinary code methods. Cover non-POST refusal in LP7 and task 2.2.

CHANGES_APPLIED: n/a
## Rebuttals
- B1 accepted. D4, LP7 and task 2.2 include the requested text. No repository caller uses GET for sign-in. The coordinator will put the all-mode rule to the owner with the build decision.
- All four cuts accepted. Tasks 1.2 and 2.2 narrow the bind and request cases. Tests 09, 13, 31, 32 and the walkthrough cover the work removed from 07, 10 and 12. D4 explains why `Server.addMiddleware` would affect unrelated requests.
- Keep the production walkthrough. `tool/evaluation/test/console_sign_in.mjs:22-85,334-395` creates an evaluation install, reads its private files and restarts its Compose service. The candidate publishes no ports (`tool/packaging/test/compose.yaml:1,26-28,82-86`). Running that script against the candidate would require new setup and browser networking. Task 3.3 checks a cookie stream and a live change on the compiled server.

The coordinator runs round two on fixes and their effects only. Implementation still needs that verdict and owner approval.
