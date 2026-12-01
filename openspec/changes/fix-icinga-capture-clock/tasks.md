# Tasks

## Test map

No spec delta. The existing Event Streams redaction scenarios still map to their end-to-end tests.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Replay fixture only | Capture stays fresh at a far-future receipt | `correlia_server/test/unit/ingest/icinga2_stream_decoder_test.dart` | `captured_acknowledgement_replay_is_fresh_at_a_far_future_receipt` | green |
| Echoed authentication secrets are redacted before admission | Password echoed after a successful subscription | `correlia_server/test/e2e/icinga2_stream_secrets_e2e_test.dart` | `password_echoed_after_a_successful_subscription` | green |
| Echoed authentication secrets are redacted before admission | Password echoed through JSON string escaping | `correlia_server/test/e2e/icinga2_stream_secrets_e2e_test.dart` | `escaped_password_is_redacted_in_stream_and_sync` | green |

## 1. Retimestamp the redaction replays

- [x] 1.1 Add the fixed far-future regression first. Decode the original and the replay and classify both with the same far-future UTC receipt supplied as the replay sender time. Verify the untouched capture is late and that the replay fails the ready assertion before retiming.
- [x] 1.2 Implement retiming in the shared fixture and document C1 on `replayCapturedAcknowledgement`. Pass one current UTC sample after startup in each affected test. In the escaped case, use it for the sync repair too, and set the services body before releasing sync. Run the decoder tests and the redaction end-to-end file; the regression must prove the supplied source time and leave the other capture fields intact.
- [x] 1.3 Record the suite scan. Trace captured JSON inputs through decoding and any lateness checks. List any other replay without a controlled sender or receipt time, or record why the existing users are not affected.

## Capture scan

No other fixed sender timestamps reached the lateness check against a live receipt clock.

- Stream decoder, key, kind and capture-integrity tests do not need a live receipt. `icinga2_stream_pipeline_test.dart` already retimes the captured acknowledgements. `icinga2_stream_backpressure_test.dart` injects the receipt clock and uses its capture to test invalid JSON. `decoder_dispatch_test.dart` retimes the check result against its fixed receipt.
- `icinga2_capture_pipeline_test.dart` derives the receipt from each capture. `thanos_tenant_test.dart` injects the ingress clock, and `row_decode_test.dart` seeds a fixed receipt for its Thanos capture.
- `streamDbCheck` takes sender time from its caller. The live ingress pressure and NATS demo tests also supply current sender time rather than replaying fixed timestamps.

## Workflow follow-up

- Open and watch the PR after the independent Claude pre-ship review.
- Archive on the PR branch after review and Linux verification pass. Run strict OpenSpec validation after the archive move. Do not merge.
