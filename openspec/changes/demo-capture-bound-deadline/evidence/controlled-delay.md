# Controlled capture delay

The temporary fault in `correlia_server/lib/src/matcher/matcher_regex_worker.dart` put the reply for `(x+)`, group 1, on a 1,025-character input behind a 35 ms timer. It did not change the regex or its deadline. The fault is not part of the change.

```dart
if (pattern == '(x+)' && input.length == 1025 && group == 1) {
  Timer(const Duration(milliseconds: 35), () => owner.send((value: value)));
} else {
  owner.send((value: value));
}
```

Run `test/e2e/enrichment_demo_e2e_test.dart` from `correlia_server` with the `e2e` tag and the exact test name `concurrent mise checks use independent stacks`.

- Before the fix (`9a5637a`): both stacks exited 1, both released their runs, and the test failed. Both reported `alertmanager firing: enrichment failure expected (matcher, too_long, demo-capture-bound), got (matcher, regex_timeout, demo-capture-bound)`.
- After the fix, with the same fault: the concurrent test passed. Both stacks verified the link-count failure, preserved the other rule's changes, and released their runs. The demo no longer calls the delayed capture.
- Under the same fault, all four `matcher capture of` cases in `test/unit/matcher/actions_test.dart` passed. Direct and staged evaluation applied the 1,024-character capture and returned `too_long` with complete rollback for the 1,025-character capture.
- After removing the fault: the two named demo end-to-end tests and all 67 tests in `actions_test.dart`, `rule_simulation_test.dart` and `enrichment_demo_evidence_test.dart` passed. Scoped Dart analysis reported no errors.
