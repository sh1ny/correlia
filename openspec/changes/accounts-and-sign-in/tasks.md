# Tasks

## Test map

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| change-feed → Read incidents through the local console boundary | CF1 local reads are separate from operator access | `correlia_server/test/e2e/incident_console_e2e_test.dart` | `CF1 local reads are separate from operator access` | red |
| change-feed → Read incidents through the local console boundary | CF2 denied requests do not inspect incidents | `correlia_server/test/e2e/incident_console_e2e_test.dart` | `CF2 denied requests do not inspect incidents` | red |
| change-feed → Read incidents through the local console boundary | CF3 sensitive fields stay inside their boundaries | `correlia_server/test/e2e/incident_console_e2e_test.dart` | `CF3 sensitive fields stay inside their boundaries` | red |
| change-feed → Operator activity carries attribution without note text | Operator moves and notes carry metadata only | `correlia_server/test/e2e/incident_operator_race_e2e_test.dart` | `Operator moves and notes carry metadata only` | red |
| change-feed → Operator activity carries attribution without note text | A rollback leaves no feed marker for private data | `correlia_server/test/e2e/incident_operator_race_e2e_test.dart` | `Several statements use up the same deadline` | green |
| change-feed → Operator activity carries attribution without note text | CF29 a person and a machine with the same name | `correlia_server/test/e2e/incident_operator_race_e2e_test.dart` | `CF29 a person and a machine with the same name` | red |
| change-feed → Operator activity carries attribution without note text | CF29b labels after removal, reinvitation and handover | `correlia_server/test/e2e/incident_operator_race_e2e_test.dart` | `CF29b labels after removal, reinvitation and handover` | red |
| change-feed → Wake-up stream liveness | UI-3b blocker without activity | `correlia_server/test/e2e/live_feed_e2e_test.dart` | `UI-3b blocker without activity` | red |
| change-feed → Wake-up stream liveness | Stream dropped and resumed | test/e2e/live_feed_e2e_test.dart | stream_dropped_and_resumed | green |
| change-feed → Wake-up stream liveness | CF30 a wake-up withheld by the access gate | `correlia_server/test/e2e/live_feed_e2e_test.dart` | `CF30 a wake-up withheld by the access gate` | red |
| change-feed → Feed reads only below the watermark | UI-3a a late-committing transaction is never skipped | test/db/change_feed_test.dart | ui_3a_late_committing_transaction_never_skipped | green |
| change-feed → Feed reads only below the watermark | Page limit | test/db/change_feed_test.dart | page_limit | green |
| change-feed → Feed reads only below the watermark | CF31 a scope that leaves every entry out | `correlia_server/test/db/incident_console_feed_test.dart` | `CF31 a scope that leaves every entry out` | red |
| change-feed → Snapshot and feed handover | Change committed during the snapshot | test/db/change_feed_test.dart | change_committed_during_snapshot | green |
| change-feed → Snapshot and feed handover | Handover under a scope that allows nothing | `correlia_server/test/db/incident_console_feed_test.dart` | `Handover under a scope that allows nothing` | red |
| change-feed → Snapshot and feed handover | Repeated change in snapshot and feed | test/db/change_feed_test.dart | repeated_change_in_snapshot_and_feed | green |
| change-feed → Follow incident changes without splitting the current view | CF8 commits during snapshot handover and pagination are not lost | `correlia_server/test/db/incident_console_feed_test.dart` | `cf8_commits_during_snapshot_handover_and_pagination_are_not_lost` | green |
| change-feed → Follow incident changes without splitting the current view | CF9 count-only changes move together | `correlia_server/test/db/incident_console_feed_test.dart` | `cf9_count_only_changes_move_together` | green |
| change-feed → Follow incident changes without splitting the current view | CF10 boundary replacements need no client guess | `correlia_server/test/db/incident_console_feed_test.dart` | `cf10_boundary_replacements_need_no_client_guess` | green |
| change-feed → Follow incident changes without splitting the current view | CF11 cursor rejection and stopped watermark | `correlia_server/test/db/incident_console_feed_test.dart` | `CF11 cursor rejection and stopped watermark` | red |
| change-feed → Follow incident changes without splitting the current view | CF12 visible chronology excludes notes | `correlia_server/test/db/incident_console_feed_test.dart` | `cf12_visible_chronology_excludes_notes` | green |
| change-feed → Follow incident changes without splitting the current view | CF13 one read sees both sides of a move | `correlia_server/test/db/incident_console_feed_test.dart` | `cf13_one_read_sees_both_sides_of_a_move` | green |
| change-feed → Follow incident changes without splitting the current view | CF27 projection changes without an incident version step | `correlia_server/test/db/incident_console_feed_test.dart` | `cf27_projection_changes_without_an_incident_version_step` | green |
| change-feed → Bound incident read work without blocking correlation | CF25 competing reads get a bounded busy result | `correlia_server/test/db/incident_console_feed_test.dart` | `CF25 competing reads get a bounded busy result` | red |
| change-feed → Bound incident read work without blocking correlation | CF26 the read deadline closes its transaction | `correlia_server/test/db/incident_console_read_budget_test.dart` | `cf26_the_read_deadline_closes_its_transaction` | green |
| change-feed → Capture the incident window and counts together | CF4 both sides of the 500 boundary | `correlia_server/test/db/incident_console_feed_test.dart` | `CF4 both sides of the 500 boundary` | red |
| change-feed → Capture the incident window and counts together | CF5 ordering does not recalculate incident severity | `correlia_server/test/db/incident_console_feed_test.dart` | `cf5_ordering_does_not_recalculate_incident_severity` | green |
| change-feed → Capture the incident window and counts together | CF6 hidden groups are not omitted rows | `correlia_server/test/db/incident_console_feed_test.dart` | `CF6 hidden groups are not omitted rows` | red |
| change-feed → Capture the incident window and counts together | CF7 publications without incident activity | `correlia_server/test/db/incident_console_feed_test.dart` | `cf7_publications_without_incident_activity` | green |
| change-feed → Capture the incident window and counts together | CF4b a scope that allows nothing sees no window and no totals | `correlia_server/test/db/incident_console_feed_test.dart` | `CF4b a scope that allows nothing sees no window and no totals` | red |
| evaluation-packaging → Keep network access local | PK3 Console reads and streams work from the host | `tool/evaluation/test/network_test.dart` | `PK3 Console reads and streams work from the host` | red |
| evaluation-packaging → Keep network access local | PK4 A separate peer cannot dial the stack | `tool/evaluation/test/network_test.dart` | `PK4 A separate peer cannot dial the stack` | red |
| evaluation-packaging → Keep network access local | PK5 Native and container console policy stays strict | `tool/evaluation/test/network_test.dart` | `PK5 Native and container console policy stays strict` | red |
| evaluation-packaging → Keep network access local | PK18 Internal output works without an outbound path | `tool/evaluation/test/network_test.dart` | `PK18 Internal output works without an outbound path` | red |
| evaluation-packaging → Keep network access local | PK20 An occupied port prevents the local relay from starting | `tool/evaluation/test/network_test.dart` | `PK20 An occupied port prevents the local relay from starting` | red |
| evaluation-packaging → Accept only private runtime credentials | PK8 First use and restart keep private credentials | `tool/evaluation/test/credentials_test.dart` | `setup_and_restart_keep_private_files_and_working_key` | green |
| evaluation-packaging → Accept only private runtime credentials | PK9 Missing or invalid credentials fail closed | `tool/evaluation/test/credentials_test.dart` | `PK9 Missing or invalid credentials fail closed` | red |
| evaluation-packaging → Accept only private runtime credentials | PK10 Known runtime values do not leave private files | `tool/evaluation/test/bundle_test.dart`; `tool/evaluation/test/credentials_test.dart` | `canaries_absent_from_context_image_history_args_and_logs`; `runtime_canaries_stay_out_of_container_metadata_and_logs` | green |
| evaluation-packaging → Accept only private runtime credentials | PK21 Interrupted setup leaves no usable partial credentials | `tool/evaluation/test/credentials_test.dart` | `interrupted_setup_does_not_replace_credentials` | green |
| evaluation-packaging → Keep the install identity stable | PK28 Replacing bundle artifacts preserves an existing installation | `tool/evaluation/test/lifecycle_test.dart` | `PK28 Replacing bundle artifacts preserves an existing installation` | red |
| evaluation-packaging → Keep the install identity stable | PK29 Existing data cannot silently acquire new credentials | `tool/evaluation/test/lifecycle_test.dart` | `PK29 Existing data cannot silently acquire new credentials` | red |
| evaluation-packaging → Sign-in codes reach a local mail catcher | PK32 the first admin's code arrives in the catcher | `tool/evaluation/test/sign_in_mail_test.dart` | `PK32 the first admin's code arrives in the catcher` | red |
| evaluation-packaging → Sign-in codes reach a local mail catcher | PK33 the inbox needs its password | `tool/evaluation/test/sign_in_mail_test.dart` | `PK33 the inbox needs its password` | red |
| evaluation-packaging → Sign-in codes reach a local mail catcher | PK34b the inbox is healthy without its password | `tool/evaluation/test/sign_in_mail_test.dart` | `PK34b the inbox is healthy without its password` | red |
| evaluation-packaging → Sign-in codes reach a local mail catcher | PK34 the catcher is not running | `tool/evaluation/test/sign_in_mail_test.dart` | `PK34 the catcher is not running` | red |
| evaluation-packaging → The bundle keeps sign-in secrets out of its logs | PK35 no sign-in secret in the container logs | `tool/evaluation/test/sign_in_mail_test.dart` | `PK35 no sign-in secret in the container logs` | red |
| evaluation-packaging → The bundle keeps sign-in secrets out of its logs | PK35b a failed start keeps private inputs out of the logs | `tool/evaluation/test/sign_in_mail_test.dart` | `PK35b a failed start keeps private inputs out of the logs` | red |
| evaluation-packaging → The bundle keeps sign-in secrets out of its logs | PK35c a service secret that does not match the key check | `tool/evaluation/test/sign_in_mail_test.dart` | `PK35c a service secret that does not match the key check` | red |
| evaluation-packaging → Existing installs gain the inbox password | PK36 upgrading an install made before this change | `tool/evaluation/test/upgrade_test.dart` | `PK36 upgrading an install made before this change` | red |
| evaluation-packaging → Existing installs gain the inbox password | PK36b start before setup, interruption and races | `tool/evaluation/test/upgrade_test.dart` | `PK36b start before setup, interruption and races` | red |
| evaluation-packaging → Existing installs gain the inbox password | PK36c another credential is missing too | `tool/evaluation/test/upgrade_test.dart` | `PK36c another credential is missing too` | red |
| evaluation-packaging → A restored database starts without sessions | PK37 a restore does not revive ended sessions | `tool/evaluation/test/restore_sessions_test.dart` | `PK37 a restore does not revive ended sessions` | red |
| evaluation-packaging → A restored database starts without sessions | PK37d a backup from before the first admin | `tool/evaluation/test/restore_sessions_test.dart` | `PK37d a backup from before the first admin` | red |
| evaluation-packaging → A restored database starts without sessions | PK37e a backup from before the people tables | `tool/evaluation/test/restore_sessions_test.dart` | `PK37e a backup from before the people tables` | red |
| evaluation-packaging → A restored database starts without sessions | PK37f a rollback to the older bundle | `tool/evaluation/test/restore_sessions_test.dart` | `PK37f a rollback to the older bundle` | red |
| evaluation-packaging → A restored database starts without sessions | PK37b a failed reset keeps the stack down | `tool/evaluation/test/restore_sessions_test.dart` | `PK37b a failed reset keeps the stack down` | red |
| evaluation-packaging → A restored database starts without sessions | PK37h a reset whose outcome is unknown | `tool/evaluation/test/restore_sessions_test.dart` | `PK37h a reset whose outcome is unknown` | red |
| evaluation-packaging → A restored database starts without sessions | PK37c the instructions say what comes back | `tool/evaluation/test/restore_sessions_test.dart` | `PK37c the instructions say what comes back` | red |
| icinga2-event-streams → Consumer status | Status read locally | `correlia_server/test/db/icinga2_stream_status_test.dart` | `Status read locally` | red |
| icinga2-event-streams → Consumer status | Holder died with no replacement | `correlia_server/test/db/icinga2_stream_status_test.dart` + `correlia_server/test/e2e/icinga2_stream_consumer_e2e_test.dart` | `holder_died_with_no_replacement` | green |
| icinga2-event-streams → Consumer status | Status method in production | `correlia_server/test/db/icinga2_stream_status_test.dart` | `Status method in production` | red |
| icinga2-event-streams → Event Streams setup documentation | Setup items present | n/a: checked by the pre-review sweep (task 12.2); tests never read docs | pre-review sweep | n/a |
| icinga2-event-streams → Event Streams setup documentation | IS1 no claim of open status access | n/a: checked by the pre-review sweep (task 12.2); tests never read docs | pre-review sweep | n/a |
| incident-operator-api → Authenticate incident operators separately | An incident credential identifies the actor | `correlia_server/test/e2e/incident_operator_e2e_test.dart` | `An incident credential identifies the actor` | green |
| incident-operator-api → Authenticate incident operators separately | Access is denied before incident lookup | `correlia_server/test/e2e/incident_operator_person_e2e_test.dart` | `Access is denied before incident lookup` | red |
| incident-operator-api → Authenticate incident operators separately | Bad credential configuration fails closed | `correlia_server/test/e2e/incident_operator_person_e2e_test.dart` | `Bad credential configuration fails closed` | red |
| incident-operator-api → Authenticate incident operators separately | IO1 a signed-in operator acts as themselves | `correlia_server/test/e2e/incident_operator_person_e2e_test.dart` | `IO1 a signed-in operator acts as themselves` | red |
| incident-operator-api → Authenticate incident operators separately | IO2 a signed-in viewer is refused | `correlia_server/test/e2e/incident_operator_person_e2e_test.dart` | `IO2 a signed-in viewer is refused` | red |
| incident-operator-api → Authenticate incident operators separately | IO3 a person's request keys are their own | `correlia_server/test/e2e/incident_operator_person_e2e_test.dart` | `IO3 a person's request keys are their own` | red |
| incident-operator-api → Retried actions have one committed result | Lost replies do not repeat actions | `correlia_server/test/e2e/incident_operator_delivery_e2e_test.dart` | `Lost replies do not repeat actions` | green |
| incident-operator-api → Retried actions have one committed result | Concurrent use of the same key | `correlia_server/test/e2e/incident_operator_e2e_test.dart` | `Concurrent use of the same key` | green |
| incident-operator-api → Retried actions have one committed result | Reusing a committed key with different inputs | `correlia_server/test/e2e/incident_operator_e2e_test.dart` | `Reusing a committed key with different inputs` | green |
| incident-operator-api → Retried actions have one committed result | A refused action does not reserve the key | `correlia_server/test/e2e/incident_operator_delivery_e2e_test.dart` | `A refused action does not reserve the key` | green |
| incident-operator-api → Retried actions have one committed result | IO4 a stored result outside the caller's scope | `correlia_server/test/e2e/incident_operator_person_e2e_test.dart` | `IO4 a stored result outside the caller's scope` | red |
| incident-operator-api → Retried actions have one committed result | IO4b each side of a merge or link | `correlia_server/test/e2e/incident_operator_person_e2e_test.dart` | `IO4b each side of a merge or link` | red |
| incident-operator-api → Retried actions have one committed result | IO4c each direction of a split | `correlia_server/test/e2e/incident_operator_person_e2e_test.dart` | `IO4c each direction of a split` | red |
| incident-operator-api → Retried actions have one committed result | IO4d a resend at the storage limit | `correlia_server/test/e2e/incident_operator_person_e2e_test.dart` | `IO4d a resend at the storage limit` | red |
| incident-operator-api → Retried actions have one committed result | IO4f an uncovered input under storage pressure | `correlia_server/test/e2e/incident_operator_person_e2e_test.dart` | `IO4f an uncovered input under storage pressure` | red |
| incident-operator-api → Retried actions have one committed result | IO4e a conflict on two connections | `correlia_server/test/e2e/incident_operator_person_e2e_test.dart` | `IO4e a conflict on two connections` | red |
| incident-operator-api → Shared storage limits all new operator mutations | Shared storage refusal does not inspect incidents | `correlia_server/test/e2e/incident_operator_delivery_e2e_test.dart` | `Shared storage refusal does not inspect incidents` | green |
| incident-operator-api → Shared storage limits all new operator mutations | Receipts and private note reads work at the storage limit | `correlia_server/test/e2e/incident_operator_person_e2e_test.dart` | `Receipts and private note reads work at the storage limit` | red |
| incident-operator-api → Notes are private and append-only | Private notes stay with their incident | `correlia_server/test/e2e/incident_operator_moves_e2e_test.dart` | `Private notes stay with their incident` | green |
| incident-operator-api → Notes are private and append-only | Exact byte bound and invalid text | `correlia_server/test/e2e/incident_operator_e2e_test.dart` | `Exact byte bound and invalid text` | green |
| incident-operator-api → Notes are private and append-only | Note paging and denied reads | `correlia_server/test/e2e/incident_operator_person_e2e_test.dart` | `Note paging and denied reads` | red |
| incident-operator-api → Notes are private and append-only | Invalid note list parameters do not expose notes | `correlia_server/test/e2e/incident_operator_e2e_test.dart` | `Invalid note list parameters do not expose notes` | green |
| method-access → Every method declares who may call it | MA1 the access test covers the generated protocol | `correlia_server/test/e2e/method_access_fixture_e2e_test.dart` | `MA1 the access test covers the generated protocol` | red |
| method-access → Every method declares who may call it | MA1b the access test covers the exceptional cases | `correlia_server/test/e2e/method_access_fixture_e2e_test.dart` | `MA1b the access test covers the exceptional cases` | red |
| method-access → Every method declares who may call it | MA2 a new method without an entry is refused | `correlia_server/test/e2e/method_access_fixture_e2e_test.dart` | `MA2 a new method without an entry is refused` | red |
| method-access → Every method declares who may call it | MA2b a method without an entry before startup and on a worker | `correlia_server/test/e2e/method_access_fixture_e2e_test.dart` | `MA2b a method without an entry before startup and on a worker` | red |
| method-access → What each rule allows | MA15 a rule is met or not | `correlia_server/test/e2e/method_access_fixture_e2e_test.dart` | `MA15 a rule is met or not` | red |
| method-access → Rules of the existing methods | MA16 the existing reads need a viewer | `correlia_server/test/e2e/method_access_fixture_e2e_test.dart` | `MA16 the existing reads need a viewer` | red |
| method-access → Rules of the new methods | MA17 sign-in needs no session and people need an admin | `correlia_server/test/e2e/method_access_fixture_e2e_test.dart` | `MA17 sign-in needs no session and people need an admin` | red |
| method-access → Calls are judged in one order | MA3b requests that fail two stages | `correlia_server/test/e2e/access_order_e2e_test.dart` | `MA3b requests that fail two stages` | red |
| method-access → Calls are judged in one order | MA3c the incident header filter across bodies, methods and credentials | `correlia_server/test/e2e/access_order_e2e_test.dart` | `MA3c the incident header filter across bodies, methods and credentials` | red |
| method-access → Calls are judged in one order | MA3 SEC-4 a viewer calls an operator action | `correlia_server/test/e2e/access_order_e2e_test.dart` | `MA3 SEC-4 a viewer calls an operator action` | red |
| method-access → Calls are judged in one order | MA4 no session | `correlia_server/test/e2e/access_order_e2e_test.dart` | `MA4 no session` | red |
| method-access → Calls are judged in one order | MA4d a stale handle is judged before the role | `correlia_server/test/e2e/access_order_e2e_test.dart` | `MA4d a stale handle is judged before the role` | red |
| method-access → Calls are judged in one order | MA4f a stale handle on an operator action | `correlia_server/test/e2e/access_order_e2e_test.dart` | `MA4f a stale handle on an operator action` | red |
| method-access → Only person rules and sign-out read the session | MA19 a failing lookup leaves other rules alone | `correlia_server/test/db/access_lookup_test.dart` | `MA19 a failing lookup leaves other rules alone` | red |
| method-access → Process role and startup | MA4b calls before startup finishes | `correlia_server/test/e2e/access_roles_e2e_test.dart` | `MA4b calls before startup finishes` | red |
| method-access → Process role and startup | MA4c a person on a worker | `correlia_server/test/e2e/access_roles_e2e_test.dart` | `MA4c a person on a worker` | red |
| method-access → Process role and startup | MA4e the worker's own filter | `correlia_server/test/e2e/access_roles_e2e_test.dart` | `MA4e the worker's own filter` | red |
| method-access → How a refusal looks on each transport | MA18 each transport's refusal | `correlia_server/test/e2e/access_answers_e2e_test.dart` | `MA18 each transport's refusal` | red |
| method-access → How a refusal looks on each transport | MA18b a rule that stops allowing an open stream | `correlia_server/test/e2e/access_answers_e2e_test.dart` | `MA18b a rule that stops allowing an open stream` | red |
| method-access → How a refusal looks on each transport | MA18c a stored role that is not a role | `correlia_server/test/e2e/access_answers_e2e_test.dart` | `MA18c a stored role that is not a role` | red |
| method-access → How a refusal looks on each transport | MA18d machines do not depend on a failing lookup | `correlia_server/test/e2e/access_answers_e2e_test.dart` | `MA18d machines do not depend on a failing lookup` | red |
| method-access → One check takes the caller, the action and the resource | MA5 a check that refuses everything | `correlia_server/test/unit/access/access_check_test.dart` | `MA5 a check that refuses everything` | red |
| method-access → One check takes the caller, the action and the resource | MA5b a check that allows nothing in scope | `correlia_server/test/unit/access/access_check_test.dart` | `MA5b a check that allows nothing in scope` | red |
| method-access → One check takes the caller, the action and the resource | MA5e a reused request id across methods | `correlia_server/test/unit/access/access_check_test.dart` | `MA5e a reused request id across methods` | red |
| method-access → One check takes the caller, the action and the resource | MA5d a partial scope fails closed | `correlia_server/test/unit/access/access_check_test.dart` | `MA5d a partial scope fails closed` | red |
| method-access → One check takes the caller, the action and the resource | MA5c a replayed result outside the scope | `correlia_server/test/unit/access/access_check_test.dart` | `MA5c a replayed result outside the scope` | red |
| method-access → One check takes the caller, the action and the resource | MA6 a machine credential is not a session | `correlia_server/test/unit/access/access_check_test.dart` | `MA6 a machine credential is not a session` | red |
| method-access → Streams stay checked while open | MA7 a stream outlives its session | `correlia_server/test/db/session_watch_test.dart` | `MA7 a stream outlives its session` | red |
| method-access → Streams stay checked while open | MA7b checks fail | `correlia_server/test/db/session_watch_test.dart` | `MA7b checks fail` | red |
| method-access → Streams stay checked while open | MA7f unequal batches do not stop a healthy stream | `correlia_server/test/db/session_watch_test.dart` | `MA7f unequal batches do not stop a healthy stream` | red |
| method-access → Streams stay checked while open | MA7g a stream registers just after a tick picked its sessions | `correlia_server/test/db/session_watch_test.dart` | `MA7g a stream registers just after a tick picked its sessions` | red |
| method-access → Streams stay checked while open | MA7c a slow check does not undo a newer one | `correlia_server/test/db/session_watch_test.dart` | `MA7c a slow check does not undo a newer one` | red |
| method-access → Streams stay checked while open | MA7d a paused stream across a revocation | `correlia_server/test/db/session_watch_test.dart` | `MA7d a paused stream across a revocation` | red |
| method-access → Streams stay checked while open | MA7e checks starved of connections | `correlia_server/test/db/session_watch_test.dart` | `MA7e checks starved of connections` | red |
| method-access → Streams stay checked while open | MA8 opening without a session | `correlia_server/test/db/session_watch_test.dart` | `MA8 opening without a session` | red |
| method-access → Open streams are bounded | MA8b too many streams for one session | `correlia_server/test/db/stream_limits_test.dart` | `MA8b too many streams for one session` | red |
| method-access → Open streams are bounded | MA8c too many streams in a process | `correlia_server/test/db/stream_limits_test.dart` | `MA8c too many streams in a process` | red |
| method-access → Open streams are bounded | MA8d two streams race for the last place | `correlia_server/test/db/stream_limits_test.dart` | `MA8d two streams race for the last place` | red |
| method-access → Access work has its own admission and one deadline | MA20 a burst of lookups | `correlia_server/test/db/access_admission_test.dart` | `MA20 a burst of lookups` | red |
| method-access → Access work has its own admission and one deadline | MA20h account reads with a busy main pool | `correlia_server/test/db/access_admission_test.dart` | `MA20h account reads with a busy main pool` | red |
| method-access → Access work has its own admission and one deadline | MA20c the write places and a late connection | `correlia_server/test/db/access_admission_test.dart` | `MA20c the write places and a late connection` | red |
| method-access → Access work has its own admission and one deadline | MA20e stalls and commits on both pools | `correlia_server/test/db/access_admission_test.dart` | `MA20e stalls and commits on both pools` | red |
| method-access → Access work has its own admission and one deadline | MA20f the lock cutoff and its boundary | `correlia_server/test/db/access_admission_test.dart` | `MA20f the lock cutoff and its boundary` | red |
| method-access → Access work has its own admission and one deadline | MA20g public sign-in traffic does not reach the key-check place | `correlia_server/test/db/access_admission_test.dart` | `MA20g public sign-in traffic does not reach the key-check place` | red |
| method-access → Access work has its own admission and one deadline | MA20b an operator call's deadline includes the lookup | `correlia_server/test/db/access_admission_test.dart` | `MA20b an operator call's deadline includes the lookup` | red |
| method-access → Access work has its own admission and one deadline | MA20d the notes timeout inside the call's deadline | `correlia_server/test/db/access_admission_test.dart` | `MA20d the notes timeout inside the call's deadline` | red |
| method-access → Every listener answers only on loopback | MA9 another machine cannot connect | `correlia_server/test/unit/access/loopback_bind_test.dart` | `MA9 another machine cannot connect` | red |
| method-access → Every listener answers only on loopback | MA9b a listener configured for another address | `correlia_server/test/unit/access/loopback_bind_test.dart` | `MA9b a listener configured for another address` | red |
| method-access → Requests name a local host and an allowed origin | MA10 a page on another origin or host | `correlia_server/test/e2e/host_origin_e2e_test.dart` | `MA10 a page on another origin or host` | red |
| method-access → Requests name a local host and an allowed origin | MA10d another origin cannot set or clear the session | `correlia_server/tool/demo/test/browser_access_test.dart` | `MA10d another origin cannot set or clear the session` | red |
| method-access → Requests name a local host and an allowed origin | MA10b reloading a console page | `correlia_server/test/e2e/host_origin_e2e_test.dart` | `MA10b reloading a console page` | red |
| method-access → Requests name a local host and an allowed origin | MA10c a machine header with a cookie and no Origin | `correlia_server/test/e2e/host_origin_e2e_test.dart` | `MA10c a machine header with a cookie and no Origin` | red |
| method-access → Requests name a local host and an allowed origin | MA10e a preflight | `correlia_server/test/e2e/host_origin_e2e_test.dart` | `MA10e a preflight` | red |
| method-access → Console origins are configured and checked at start | MA10f a bad origin list | `correlia_server/test/e2e/console_origin_e2e_test.dart` | `MA10f a bad origin list` | red |
| method-access → Console origins are configured and checked at start | MA10h each shipped origin list works | `correlia_server/tool/demo/test/browser_access_test.dart` | `MA10h each shipped origin list works` | red |
| method-access → Console origins are configured and checked at start | MA10i the runner moves the web port | `correlia_server/test/e2e/console_origin_e2e_test.dart` | `MA10i the runner moves the web port` | red |
| method-access → Console origins are configured and checked at start | MA10j the console's API address follows the origin's host | `correlia_server/tool/demo/test/browser_access_test.dart` | `MA10j the console's API address follows the origin's host` | red |
| method-access → Console origins are configured and checked at start | MA10k an IPv6 console origin | `correlia_server/tool/demo/test/browser_access_test.dart` | `MA10k an IPv6 console origin` | red |
| method-access → Console origins are configured and checked at start | MA10g local tools need a listed origin | `correlia_server/test/e2e/console_origin_e2e_test.dart` | `MA10g local tools need a listed origin` | red |
| method-access → Person rules compare the session header | MA21 a header from another session | `correlia_server/test/e2e/session_header_e2e_test.dart` | `MA21 a header from another session` | red |
| method-access → Person rules compare the session header | MA21c sign-out with an Authorization header | `correlia_server/test/e2e/session_header_e2e_test.dart` | `MA21c sign-out with an Authorization header` | red |
| method-access → Person rules compare the session header | MA21b a session secret in the Authorization header | `correlia_server/test/e2e/session_header_e2e_test.dart` | `MA21b a session secret in the Authorization header` | red |
| method-access → Machine credentials keep their scopes | MA11 machine credentials still work | `correlia_server/test/e2e/machine_credentials_e2e_test.dart` | `MA11 machine credentials still work` | red |
| method-access → Machine credentials keep their scopes | MA11b a bad header never falls back to the cookie | `correlia_server/test/e2e/machine_credentials_e2e_test.dart` | `MA11b a bad header never falls back to the cookie` | red |
| method-access → Machine credentials keep their scopes | MA11c a signed-in operator without machine files | `correlia_server/test/e2e/machine_credentials_e2e_test.dart` | `MA11c a signed-in operator without machine files` | red |
| method-access → Machine credentials keep their scopes | MA11d a machine's own errors are not access errors | `correlia_server/test/e2e/machine_credentials_e2e_test.dart` | `MA11d a machine's own errors are not access errors` | red |
| method-access → Machine credentials keep their scopes | MA12 a person cannot use the dead-letter methods | `correlia_server/test/e2e/machine_credentials_e2e_test.dart` | `MA12 a person cannot use the dead-letter methods` | red |
| method-access → Local tools keep the local rule | MA13 local tool in development | `correlia_server/test/e2e/local_tools_access_e2e_test.dart` | `MA13 local tool in development` | red |
| method-access → Local tools keep the local rule | MA13b local tool Origin cases | `correlia_server/test/e2e/local_tools_access_e2e_test.dart` | `MA13b local tool Origin cases` | red |
| method-access → Local tools keep the local rule | MA13c local tools on a worker | `correlia_server/test/e2e/local_tools_access_e2e_test.dart` | `MA13c local tools on a worker` | red |
| method-access → Local tools keep the local rule | MA14 local tool in production | `correlia_server/test/e2e/local_tools_access_e2e_test.dart` | `MA14 local tool in production` | red |
| method-access → What a refused or failed call may write | MA22 refusals and failures with a due use | `correlia_server/test/db/refused_call_writes_test.dart` | `MA22 refusals and failures with a due use` | red |
| method-access → What a refused or failed call may write | MA22b accounting, upkeep and unknown commits | `correlia_server/test/db/refused_call_writes_test.dart` | `MA22b accounting, upkeep and unknown commits` | red |
| method-access → What a refused or failed call may write | MA22c an operator action commits and loses its acknowledgement | `correlia_server/test/db/refused_call_writes_test.dart` | `MA22c an operator action commits and loses its acknowledgement` | red |
| operator-console → Distinguish stale data, denied access and server failures | UI25 connection loss and recovery preserve the view | `correlia_flutter/test/incident_feed_controller_test.dart`, `correlia_flutter/test/alert_feed_controller_test.dart` | `ui25_connection_loss_and_recovery_preserve_the_view`, `ui25 a failed retry never claims the connection returned`, `ui25 Alerts claims a reconnect only after a wake-up or reply` | green |
| operator-console → Distinguish stale data, denied access and server failures | UI26 show held-back delay only for quiet Alerts reads | `correlia_flutter/test/alert_feed_controller_test.dart` | `ui26_show_held_back_delay_only_for_quiet_alerts_reads` | green |
| operator-console → Distinguish stale data, denied access and server failures | UI27 refusal clears the whole console session | `correlia_flutter/test/console_access_states_test.dart` | `UI27 refusal clears the whole console session` | red |
| operator-console → Distinguish stale data, denied access and server failures | UI27b an ended session goes to sign-in | `correlia_flutter/test/console_access_states_test.dart` | `UI27b an ended session goes to sign-in` | red |
| operator-console → Distinguish stale data, denied access and server failures | UI27c a signed-out answer while another person is signed in | `correlia_flutter/test/console_access_states_test.dart` | `UI27c a signed-out answer while another person is signed in` | red |
| operator-console → Distinguish stale data, denied access and server failures | UI28 server errors do not look like denied access | `correlia_flutter/test/console_access_states_test.dart` | `UI28 server errors do not look like denied access` | red |
| operator-console → Distinguish stale data, denied access and server failures | UI32 a first transport failure is offline rather than a server error | `correlia_flutter/test/incident_feed_controller_test.dart` | `ui32_a_first_transport_failure_is_offline_rather_than_a_server_error` | green |
| operator-console → Distinguish stale data, denied access and server failures | UI33 busy incident reads do not clear a list | `correlia_flutter/test/incident_feed_controller_test.dart` | `ui33_busy_incident_reads_do_not_clear_a_list` | green |
| operator-console → Bounded partial snapshot | Snapshot bound exceeded | `correlia_flutter/test/incident_console_test.dart` | `Snapshot bound exceeded` | red |
| operator-console → Bounded partial snapshot | Complete list grows past the limit | correlia_flutter/test/alert_feed_controller_test.dart; correlia_flutter/test/alert_list_page_test.dart | complete_list_grows_past_limit; growing_list_does_not_claim_zero_omitted_alerts | green |
| operator-console → Bounded partial snapshot | Partial list refills after a resolution | correlia_flutter/test/alert_feed_controller_test.dart | partial_list_refills_after_resolution | green |
| operator-console → Bounded partial snapshot | No alerts and no omitted count under an empty scope | `correlia_flutter/test/incident_console_test.dart` | `No alerts and no omitted count under an empty scope` | red |
| operator-console → The console starts from a session | CS1 opening the console without a session | `correlia_flutter/test/console_session_start_test.dart` | `CS1 opening the console without a session` | red |
| operator-console → The console starts from a session | CS2 opening sign-in while signed in | `correlia_flutter/test/console_session_start_test.dart` | `CS2 opening sign-in while signed in` | red |
| operator-console → The console starts from a session | CS2b public pages and return addresses | `correlia_flutter/test/console_session_start_test.dart` | `CS2b public pages and return addresses` | red |
| operator-console → A failed identity check is not a sign-out | CS2d the identity check itself is forbidden | `correlia_flutter/test/console_session_start_test.dart` | `CS2d the identity check itself is forbidden` | red |
| operator-console → A failed identity check is not a sign-out | CS2c the server cannot say who is signed in | `correlia_flutter/test/console_session_start_test.dart` | `CS2c the server cannot say who is signed in` | red |
| operator-console → Sign-in page | CS3 sign in with a code | `correlia_flutter/test/sign_in_page_test.dart` | `CS3 sign in with a code` | red |
| operator-console → Sign-in page | CS4 errors on the sign-in page | `correlia_flutter/test/sign_in_page_test.dart` | `CS4 errors on the sign-in page` | red |
| operator-console → Sign-in page | CS5 mail is not set up | `correlia_flutter/test/sign_in_page_test.dart` | `CS5 mail is not set up` | red |
| operator-console → First-admin page | CS6 create the first admin | `correlia_flutter/test/first_admin_page_test.dart` | `CS6 create the first admin` | red |
| operator-console → First-admin page | CS6b a token from the command | `correlia_flutter/test/first_admin_page_test.dart` | `CS6b a token from the command` | red |
| operator-console → First-admin page | CS7 a wrong or used token | `correlia_flutter/test/first_admin_page_test.dart` | `CS7 a wrong or used token` | red |
| operator-console → First-admin page | CS7b a refused code or a replaced token on the second step | `correlia_flutter/test/first_admin_page_test.dart` | `CS7b a refused code or a replaced token on the second step` | red |
| operator-console → First-admin page | CS7d a reply lost after its headers | `correlia_server/tool/demo/test/browser_console_session_test.dart` | `CS7d a reply lost after its headers` | red |
| operator-console → First-admin page | CS7c the first admin's reply is lost | `correlia_server/tool/demo/test/browser_console_session_test.dart` | `CS7c the first admin's reply is lost` | red |
| operator-console → A pending sign-out stops every tab | CS9m an open tab misses the pending sign-out | `correlia_server/tool/demo/test/browser_console_session_test.dart` | `CS9m an open tab misses the pending sign-out` | red |
| operator-console → Signed-in bar and sign-out | CS8 sign out | `correlia_flutter/test/session_bar_test.dart` | `CS8 sign out` | red |
| operator-console → Signed-in bar and sign-out | CS9 sign-out while offline | `correlia_flutter/test/session_bar_test.dart` | `CS9 sign-out while offline` | red |
| operator-console → Signed-in bar and sign-out | CS9b another account signs in between the check and the sign-out | `correlia_flutter/test/session_bar_test.dart` | `CS9b another account signs in between the check and the sign-out` | red |
| operator-console → Signed-in bar and sign-out | CS9j a sign-out the server answers unavailable | `correlia_flutter/test/session_bar_test.dart` | `CS9j a sign-out the server answers unavailable` | red |
| operator-console → Signed-in bar and sign-out | CS9p many pending sign-outs on one page load | `correlia_flutter/test/session_bar_test.dart` | `CS9p many pending sign-outs on one page load` | red |
| operator-console → Signed-in bar and sign-out | CS9q two stalled sends and a live session's sign-out | `correlia_flutter/test/session_bar_test.dart` | `CS9q two stalled sends and a live session's sign-out` | red |
| operator-console → Signed-in bar and sign-out | CS9r every key gets its turn | `correlia_flutter/test/session_bar_test.dart` | `CS9r every key gets its turn` | red |
| operator-console → Signed-in bar and sign-out | CS9l the page goes away while the first sign-out is in flight | `correlia_server/tool/demo/test/browser_console_session_test.dart` | `CS9l the page goes away while the first sign-out is in flight` | red |
| operator-console → Signed-in bar and sign-out | CS9n a second console port on the same host | `correlia_server/tool/demo/test/browser_console_session_test.dart` | `CS9n a second console port on the same host` | red |
| operator-console → Signed-in bar and sign-out | CS9o browser storage cannot be read | `correlia_server/tool/demo/test/browser_console_session_test.dart` | `CS9o browser storage cannot be read` | red |
| operator-console → Signed-in bar and sign-out | CS9d a remembered sign-out after the session ended | `correlia_flutter/test/session_bar_test.dart` | `CS9d a remembered sign-out after the session ended` | red |
| operator-console → A tab follows the browser's session | CS9g refusals that are not a sign-out | `correlia_flutter/test/session_follow_test.dart` | `CS9g refusals that are not a sign-out` | red |
| operator-console → A tab follows the browser's session | CS9k a stream ends because the server is starting | `correlia_flutter/test/session_follow_test.dart` | `CS9k a stream ends because the server is starting` | red |
| operator-console → A tab follows the browser's session | CS9h a tab without a stream place | `correlia_server/tool/demo/test/browser_console_session_test.dart` | `CS9h a tab without a stream place` | red |
| operator-console → A tab follows the browser's session | CS9e another tab signs out | `correlia_flutter/test/session_follow_test.dart` | `CS9e another tab signs out` | red |
| operator-console → A tab follows the browser's session | CS9c a late identity answer | `correlia_flutter/test/session_follow_test.dart` | `CS9c a late identity answer` | red |
| operator-console → A tab follows the browser's session | CS9i an offline sign-out with another tab open | `correlia_flutter/test/session_follow_test.dart` | `CS9i an offline sign-out with another tab open` | red |
| operator-console → A tab follows the browser's session | CS9f a tab that missed the other tab's sign-in | `correlia_flutter/test/session_follow_test.dart` | `CS9f a tab that missed the other tab's sign-in` | red |
| operator-console → Sign-in pages work at every width and theme | CS10 desktop and phone, light and dark | `correlia_flutter/test/sign_in_layout_test.dart` | `CS10 desktop and phone, light and dark` | red |
| operator-console → Sign-in pages work at every width and theme | CS11 focus follows the step | `correlia_flutter/test/sign_in_layout_test.dart` | `CS11 focus follows the step` | red |
| operator-console → Sign-in pages work at every width and theme | CS12 the pages in a real browser | `correlia_server/tool/demo/test/browser_console_session_test.dart` | `CS12 the pages in a real browser` | red |
| people-accounts → Three ordered roles | AC1 roles grant in order | `correlia_server/test/db/people_test.dart` | `AC1 roles grant in order` | red |
| people-accounts → Three ordered roles | AC2 a stored role that is not one of the three is refused | `correlia_server/test/db/people_test.dart` | `AC2 a stored role that is not one of the three is refused` | red |
| people-accounts → Invite an address with a role | AC3 invite and sign in | `correlia_server/test/db/people_test.dart` | `AC3 invite and sign in` | red |
| people-accounts → Invite an address with a role | AC4 malformed or repeated invitations are refused | `correlia_server/test/db/people_test.dart` | `AC4 malformed or repeated invitations are refused` | red |
| people-accounts → Change a person's role | AC5 lowering a role ends the sessions | `correlia_server/test/db/people_test.dart` | `AC5 lowering a role ends the sessions` | red |
| people-accounts → Change a person's role | AC6 raising a role keeps the sessions | `correlia_server/test/db/people_test.dart` | `AC6 raising a role keeps the sessions` | red |
| people-accounts → Change a person's role | AC7 an admin cannot change their own role | `correlia_server/test/db/people_test.dart` | `AC7 an admin cannot change their own role` | red |
| people-accounts → Remove a person | AC8 removal ends access at once | `correlia_server/test/db/people_test.dart` | `AC8 removal ends access at once` | red |
| people-accounts → Remove a person | AC8b inviting a removed address again | `correlia_server/test/db/people_test.dart` | `AC8b inviting a removed address again` | red |
| people-accounts → Remove a person | AC8c a stolen code is cut off | `correlia_server/test/db/people_test.dart` | `AC8c a stolen code is cut off` | red |
| people-accounts → Remove a person | AC8d a stolen code not yet used | `correlia_server/test/db/people_test.dart` | `AC8d a stolen code not yet used` | red |
| people-accounts → Remove a person | AC9 removing yourself or an unknown person | `correlia_server/test/db/people_test.dart` | `AC9 removing yourself or an unknown person` | red |
| people-accounts → Remove a person | AC9b a stale selection after removal and a new invitation | `correlia_server/test/db/people_test.dart` | `AC9b a stale selection after removal and a new invitation` | red |
| people-accounts → At least one admin remains | AC10 two admins lower each other at the same time | `correlia_server/test/db/people_test.dart` | `AC10 two admins lower each other at the same time` | red |
| people-accounts → At least one admin remains | AC10b an admin who loses the role mid-call | `correlia_server/test/db/people_test.dart` | `AC10b an admin who loses the role mid-call` | red |
| people-accounts → At least one admin remains | AC10e a live session with a lower role | `correlia_server/test/db/people_test.dart` | `AC10e a live session with a lower role` | red |
| people-accounts → At least one admin remains | AC10c a stolen admin session waits behind a revocation | `correlia_server/test/db/people_test.dart` | `AC10c a stolen admin session waits behind a revocation` | red |
| people-accounts → At least one admin remains | AC10d two sessions end each other | `correlia_server/test/db/people_test.dart` | `AC10d two sessions end each other` | red |
| people-accounts → At least one admin remains | AC11 lowering another admin when others remain | `correlia_server/test/db/people_test.dart` | `AC11 lowering another admin when others remain` | red |
| people-accounts → People are listed by page | AC12 paging through many people | `correlia_server/test/db/people_test.dart` | `AC12 paging through many people` | red |
| people-accounts → People are listed by page | AC13 bad list parameters | `correlia_server/test/db/people_test.dart` | `AC13 bad list parameters` | red |
| people-accounts → The first-admin token | AC14 each start replaces the token | `correlia_server/test/db/first_admin_token_test.dart` | `AC14 each start replaces the token` | red |
| people-accounts → The first-admin token | AC15b printing turned off | `correlia_server/test/db/first_admin_token_test.dart` | `AC15b printing turned off` | red |
| people-accounts → The first-admin token | AC15c the printed token is lost or stale | `correlia_server/test/db/first_admin_token_test.dart` | `AC15c the printed token is lost or stale` | red |
| people-accounts → The first-admin token | AC15 no token after the first admin | `correlia_server/test/db/first_admin_token_test.dart` | `AC15 no token after the first admin` | red |
| people-accounts → The first-admin token | AC15d two first starts | `correlia_server/test/db/first_admin_token_test.dart` | `AC15d two first starts` | red |
| people-accounts → Only a matching key changes the token | AC15e a process with the wrong key | `correlia_server/test/e2e/first_admin_token_e2e_test.dart` | `AC15e a process with the wrong key` | red |
| people-accounts → Only a matching key changes the token | AC15g a waiting process recovers while no admin exists | `correlia_server/test/e2e/first_admin_token_e2e_test.dart` | `AC15g a waiting process recovers while no admin exists` | red |
| people-accounts → Only a matching key changes the token | AC15j a key that returns to an earlier value | `correlia_server/test/e2e/first_admin_token_e2e_test.dart` | `AC15j a key that returns to an earlier value` | red |
| people-accounts → Only a matching key changes the token | AC15k a flagged reset with the matching key | `correlia_server/test/e2e/first_admin_token_e2e_test.dart` | `AC15k a flagged reset with the matching key` | red |
| people-accounts → Only a matching key changes the token | AC15l a plain reset keeps the token | `correlia_server/test/e2e/first_admin_token_e2e_test.dart` | `AC15l a plain reset keeps the token` | red |
| people-accounts → Only a matching key changes the token | AC15m two processes after a flagged reset | `correlia_server/test/e2e/first_admin_token_e2e_test.dart` | `AC15m two processes after a flagged reset` | red |
| people-accounts → Only a matching key changes the token | AC15n a lost setup reply | `correlia_server/test/e2e/first_admin_token_e2e_test.dart` | `AC15n a lost setup reply` | red |
| people-accounts → Only a matching key changes the token | AC15o a restart whose replacement does not commit | `correlia_server/test/e2e/first_admin_token_e2e_test.dart` | `AC15o a restart whose replacement does not commit` | red |
| people-accounts → Only a matching key changes the token | AC15h a waiting process recovers after the first admin exists | `correlia_server/test/e2e/first_admin_token_e2e_test.dart` | `AC15h a waiting process recovers after the first admin exists` | red |
| people-accounts → Only a matching key changes the token | AC15i setup waits while another holds the guard | `correlia_server/test/e2e/first_admin_token_e2e_test.dart` | `AC15i setup waits while another holds the guard` | red |
| people-accounts → Only a matching key changes the token | AC15f two first starts with different secrets | `correlia_server/test/e2e/first_admin_token_e2e_test.dart` | `AC15f two first starts with different secrets` | red |
| people-accounts → Create the first admin with the token and a code | AC16 the first admin signs in | `correlia_server/test/db/first_admin_claim_test.dart` | `AC16 the first admin signs in` | red |
| people-accounts → Create the first admin with the token and a code | AC16b a malformed first-admin address | `correlia_server/test/db/first_admin_claim_test.dart` | `AC16b a malformed first-admin address` | red |
| people-accounts → Create the first admin with the token and a code | AC16c the code entered with another address | `correlia_server/test/db/first_admin_claim_test.dart` | `AC16c the code entered with another address` | red |
| people-accounts → Create the first admin with the token and a code | AC17 a lost mail does not use up the token | `correlia_server/test/db/first_admin_claim_test.dart` | `AC17 a lost mail does not use up the token` | red |
| people-accounts → One first-admin claim at a time | AC18 a later claim replaces an earlier one | `correlia_server/test/db/first_admin_claim_test.dart` | `AC18 a later claim replaces an earlier one` | red |
| people-accounts → One first-admin claim at a time | AC18b a restart while a claim is pending | `correlia_server/test/db/first_admin_claim_test.dart` | `AC18b a restart while a claim is pending` | red |
| people-accounts → One first-admin claim at a time | AC18g a restart does not take the live-token shortcut | `correlia_server/test/db/first_admin_claim_test.dart` | `AC18g a restart does not take the live-token shortcut` | red |
| people-accounts → One first-admin claim at a time | AC18b2 claims within a minute | `correlia_server/test/db/first_admin_claim_test.dart` | `AC18b2 claims within a minute` | red |
| people-accounts → One first-admin claim at a time | AC18h the hourly claim limit survives a new token | `correlia_server/test/db/first_admin_claim_test.dart` | `AC18h the hourly claim limit survives a new token` | red |
| people-accounts → One first-admin claim at a time | AC18d the token command races a code entry | `correlia_server/test/db/first_admin_claim_test.dart` | `AC18d the token command races a code entry` | red |
| people-accounts → One first-admin claim at a time | AC18e two correct entries at once | `correlia_server/test/db/first_admin_claim_test.dart` | `AC18e two correct entries at once` | red |
| people-accounts → One first-admin claim at a time | AC18f answers while the budget is spent | `correlia_server/test/db/first_admin_claim_test.dart` | `AC18f answers while the budget is spent` | red |
| people-accounts → One first-admin claim at a time | AC18c the first admin's reply is lost | `correlia_server/test/db/first_admin_claim_test.dart` | `AC18c the first admin's reply is lost` | red |
| people-accounts → Server commands for people | AC19 invite from the command line | `correlia_server/test/e2e/people_commands_e2e_test.dart` | `AC19 invite from the command line` | red |
| people-accounts → Server commands for people | AC20 invite before any admin exists | `correlia_server/test/e2e/people_commands_e2e_test.dart` | `AC20 invite before any admin exists` | red |
| people-accounts → Server commands for people | AC21 bad command input | `correlia_server/test/e2e/people_commands_e2e_test.dart` | `AC21 bad command input` | red |
| people-accounts → The commands check the database first | AC21b no database | `correlia_server/test/e2e/people_commands_database_e2e_test.dart` | `AC21b no database` | red |
| people-accounts → The commands check the database first | AC21c the running embedded database | `correlia_server/test/e2e/people_commands_database_e2e_test.dart` | `AC21c the running embedded database` | red |
| people-accounts → The commands check the database first | AC21d no valid socket and no fallback | `correlia_server/test/e2e/people_commands_database_e2e_test.dart` | `AC21d no valid socket and no fallback` | red |
| people-accounts → The commands check the database first | AC21f a valid socket wins over a TCP listener | `correlia_server/test/e2e/people_commands_database_e2e_test.dart` | `AC21f a valid socket wins over a TCP listener` | red |
| people-accounts → The commands check the database first | AC21e ending every session after a restore | `correlia_server/test/e2e/people_commands_database_e2e_test.dart` | `AC21e ending every session after a restore` | red |
| people-accounts → The commands check the database first | AC21g a reset before the first admin | `correlia_server/test/e2e/people_commands_database_e2e_test.dart` | `AC21g a reset before the first admin` | red |
| people-accounts → The commands check the database first | AC21h an admin's change that commits before a reset | `correlia_server/test/e2e/people_commands_database_e2e_test.dart` | `AC21h an admin's change that commits before a reset` | red |
| people-accounts → The commands check the database first | AC21h2 an admin's change that waits behind a reset | `correlia_server/test/e2e/people_commands_database_e2e_test.dart` | `AC21h2 an admin's change that waits behind a reset` | red |
| people-accounts → The commands check the database first | AC21m the first admin's entry commits before a reset | `correlia_server/test/e2e/people_commands_database_e2e_test.dart` | `AC21m the first admin's entry commits before a reset` | red |
| people-accounts → The commands check the database first | AC21n a reset commits before the first admin's entry | `correlia_server/test/e2e/people_commands_database_e2e_test.dart` | `AC21n a reset commits before the first admin's entry` | red |
| people-accounts → The commands check the database first | AC21k a reset on an older database | `correlia_server/test/e2e/people_commands_database_e2e_test.dart` | `AC21k a reset on an older database` | red |
| people-accounts → Commands need the service key | AC21l a command with the wrong key or no key row | `correlia_server/test/e2e/people_commands_e2e_test.dart` | `AC21l a command with the wrong key or no key row` | red |
| people-accounts → Commands need the service key | AC21q a command with the right key, and the rotation | `correlia_server/test/e2e/people_commands_e2e_test.dart` | `AC21q a command with the right key, and the rotation` | red |
| people-accounts → A command's work is bounded | AC21i a command that runs too long | `correlia_server/test/e2e/people_commands_database_e2e_test.dart` | `AC21i a command that runs too long` | red |
| people-accounts → A command's work is bounded | AC21o a command that ends just in time | `correlia_server/test/e2e/people_commands_database_e2e_test.dart` | `AC21o a command that ends just in time` | red |
| people-accounts → A command's work is bounded | AC21p a commit whose outcome is unknown | `correlia_server/test/e2e/people_commands_database_e2e_test.dart` | `AC21p a commit whose outcome is unknown` | red |
| people-accounts → Access events are recorded | AC22 a removal and its sessions are recorded | `correlia_server/test/db/access_events_test.dart` | `AC22 a removal and its sessions are recorded` | red |
| people-accounts → Access events are recorded | AC23 a refused change records nothing | `correlia_server/test/db/access_events_test.dart` | `AC23 a refused change records nothing` | red |
| people-accounts → The access log is private | AC23b account changes stay private | `correlia_server/test/db/access_events_test.dart` | `AC23b account changes stay private` | red |
| people-accounts → The access log is private | AC23c a rolled-back change leaves no event | `correlia_server/test/db/access_events_test.dart` | `AC23c a rolled-back change leaves no event` | red |
| process-roles → Subsystems per role | api role | `correlia_server/test/e2e/roles_e2e_test.dart` | `api role` | red |
| process-roles → Subsystems per role | an api process without the web server | `correlia_server/test/e2e/roles_e2e_test.dart` | `an api process without the web server` | red |
| process-roles → Subsystems per role | worker role | correlia_server/test/e2e/roles_e2e_test.dart | `worker role answers 404 for the console` | green |
| process-roles → Subsystems per role | Subsystem fails to start | correlia_server/test/unit/role_runtime_test.dart | `a failing start names the subsystem and maps to a non-zero exit` | green |
| process-roles → Health endpoints in every role | Healthy server | `correlia_server/test/e2e/health_e2e_test.dart` | `Healthy server` | red |
| process-roles → Health endpoints in every role | Subsystem still starting | `correlia_server/test/e2e/health_e2e_test.dart` | `Subsystem still starting` | red |
| process-roles → Health endpoints in every role | A moved web listener keeps the process unready | `correlia_server/test/e2e/health_e2e_test.dart` | `A moved web listener keeps the process unready` | red |
| process-roles → Health endpoints in every role | Database unreachable | correlia_server/test/e2e/health_e2e_test.dart | `readyz 503 and livez 200 when the database stops` | green |
| process-roles → Health endpoints in every role | PR1 a key mismatch on a running process | `correlia_server/test/e2e/health_e2e_test.dart` | `PR1 a key mismatch on a running process` | red |
| process-roles → Health endpoints in every role | PR3c the setup lock allowance covers both waits | `correlia_server/test/e2e/health_e2e_test.dart` | `PR3c the setup lock allowance covers both waits` | red |
| process-roles → Health endpoints in every role | PR3 setup waits for the first-admin guard | `correlia_server/test/e2e/health_e2e_test.dart` | `PR3 setup waits for the first-admin guard` | red |
| process-roles → Health endpoints in every role | PR3b a running process after a reset while the guard is held | `correlia_server/test/e2e/health_e2e_test.dart` | `PR3b a running process after a reset while the guard is held` | red |
| process-roles → Health endpoints in every role | PR2 stopping a process that waits on its key | `correlia_server/test/e2e/health_e2e_test.dart` | `PR2 stopping a process that waits on its key` | red |
| process-roles → Health endpoints in every role | PR4 two setups compete | `correlia_server/test/e2e/health_e2e_test.dart` | `PR4 two setups compete` | red |
| rule-simulator → Simulate one event against active or draft rules | Simulate a pasted event against the active rules | `correlia_server/test/db/rule_simulator_test.dart` | `simulate_a_pasted_event_against_the_active_rules` | green |
| rule-simulator → Simulate one event against active or draft rules | Simulate a stored event against a draft | `correlia_server/test/db/rule_simulator_test.dart` | `simulate_a_stored_event_against_a_draft` | green |
| rule-simulator → Simulate one event against active or draft rules | Future-dated row and its later ready row | `correlia_server/test/db/rule_simulator_test.dart` | `future_dated_row_and_its_later_ready_row` | green |
| rule-simulator → Simulate one event against active or draft rules | Several rows at one key | `correlia_server/test/db/rule_simulator_test.dart` | `several_rows_at_one_key` | green |
| rule-simulator → Simulate one event against active or draft rules | Same-identity alerts in one raw batch | `correlia_server/test/db/rule_simulator_test.dart` | `same_identity_alerts_in_one_raw_batch` | green |
| rule-simulator → Simulate one event against active or draft rules | Stored duplicate from before this change | `correlia_server/test/db/rule_simulator_test.dart` | `stored_duplicate_from_before_this_change` | green |
| rule-simulator → Simulate one event against active or draft rules | Unknown stored event | `correlia_server/test/db/rule_simulator_test.dart` | `unknown_stored_event` | green |
| rule-simulator → Simulate one event against active or draft rules | Raw row no longer retained | `correlia_server/test/db/rule_simulator_test.dart` | `raw_row_no_longer_retained` | green |
| rule-simulator → Simulate one event against active or draft rules | Both or neither input given | `correlia_server/test/unit/simulator/rule_simulation_test.dart` | `both_or_neither_input_given` | green |
| rule-simulator → Simulate one event against active or draft rules | Partial or orphaned key fields | `correlia_server/test/unit/simulator/rule_simulation_test.dart` | `partial_or_orphaned_key_fields` | green |
| rule-simulator → Simulate one event against active or draft rules | Invalid pasted event | `correlia_server/test/unit/simulator/rule_simulation_test.dart` | `invalid_pasted_event` | green |
| rule-simulator → Simulate one event against active or draft rules | Oversized pasted event | `correlia_server/test/unit/simulator/rule_simulation_test.dart` | `oversized_pasted_event` | green |
| rule-simulator → Simulate one event against active or draft rules | Invalid draft | `correlia_server/test/db/rule_simulator_test.dart` | `invalid_draft` | green |
| rule-simulator → Simulate one event against active or draft rules | A draft equal to earlier content is still new | `correlia_server/test/db/rule_simulator_test.dart` | `a_draft_equal_to_earlier_content_is_still_new` | green |
| rule-simulator → Simulate one event against active or draft rules | No active matcher configuration | `correlia_server/test/db/rule_simulator_test.dart` | `no_active_matcher_configuration` | green |
| rule-simulator → Simulate one event against active or draft rules | Refused outside the local console policy | `correlia_server/test/db/rule_simulator_rpc_test.dart` | `Refused outside the local console policy` | red |
| rule-simulator → Simulate one event against active or draft rules | RS1 an unlisted Origin is refused before the local rule | `correlia_server/test/db/rule_simulator_rpc_test.dart` | `RS1 an unlisted Origin is refused before the local rule` | red |
| sign-in-sessions → Ask for a sign-in code | SI1 invited and unknown addresses look the same | `correlia_server/test/db/sign_in_codes_test.dart` | `SI1 invited and unknown addresses look the same` | red |
| sign-in-sessions → Ask for a sign-in code | SI1b failures look the same for every address | `correlia_server/test/db/sign_in_codes_test.dart` | `SI1b failures look the same for every address` | red |
| sign-in-sessions → Ask for a sign-in code | SI1c commits whose outcome is unknown | `correlia_server/test/db/sign_in_codes_test.dart` | `SI1c commits whose outcome is unknown` | red |
| sign-in-sessions → Ask for a sign-in code | SI1d a key rotation and an unknown address | `correlia_server/test/db/sign_in_codes_test.dart` | `SI1d a key rotation and an unknown address` | red |
| sign-in-sessions → Ask for a sign-in code | SI2 a new code replaces the old one | `correlia_server/test/db/sign_in_codes_test.dart` | `SI2 a new code replaces the old one` | red |
| sign-in-sessions → Ask for a sign-in code | SI2b a redraw never repeats the replaced code | `correlia_server/test/db/sign_in_codes_test.dart` | `SI2b a redraw never repeats the replaced code` | red |
| sign-in-sessions → Code requests are limited | SI3 too many requests | `correlia_server/test/db/sign_in_limits_test.dart` | `SI3 too many requests` | red |
| sign-in-sessions → Code requests are limited | SI3b two requests at the same moment | `correlia_server/test/db/sign_in_limits_test.dart` | `SI3b two requests at the same moment` | red |
| sign-in-sessions → Code requests are limited | SI3c the server-wide mail limit | `correlia_server/test/db/sign_in_limits_test.dart` | `SI3c the server-wide mail limit` | red |
| sign-in-sessions → Code requests are limited | SI4 removed people get no code | `correlia_server/test/db/sign_in_limits_test.dart` | `SI4 removed people get no code` | red |
| sign-in-sessions → Code requests are limited | SI4b a full mail queue keeps the earlier code | `correlia_server/test/db/sign_in_limits_test.dart` | `SI4b a full mail queue keeps the earlier code` | red |
| sign-in-sessions → Enter a sign-in code | SI5 a correct code signs in | `correlia_server/test/db/sign_in_codes_test.dart` | `SI5 a correct code signs in` | red |
| sign-in-sessions → Enter a sign-in code | SI6 the code expires | `correlia_server/test/db/sign_in_codes_test.dart` | `SI6 the code expires` | red |
| sign-in-sessions → Enter a sign-in code | SI7 five wrong entries end the code | `correlia_server/test/db/sign_in_codes_test.dart` | `SI7 five wrong entries end the code` | red |
| sign-in-sessions → Enter a sign-in code | SI8 malformed entries | `correlia_server/test/db/sign_in_codes_test.dart` | `SI8 malformed entries` | red |
| sign-in-sessions → Enter a sign-in code | SI8i a correct entry whose commit is not acknowledged | `correlia_server/test/db/sign_in_codes_test.dart` | `SI8i a correct entry whose commit is not acknowledged` | red |
| sign-in-sessions → Enter a sign-in code | SI8j a wrong entry whose commit is not acknowledged | `correlia_server/test/db/sign_in_codes_test.dart` | `SI8j a wrong entry whose commit is not acknowledged` | red |
| sign-in-sessions → Codes resist guessing | SI8b unknown and removed addresses cannot sign in | `correlia_server/test/db/sign_in_guessing_test.dart` | `SI8b unknown and removed addresses cannot sign in` | red |
| sign-in-sessions → Codes resist guessing | SI8c the server-wide budget | `correlia_server/test/db/sign_in_guessing_test.dart` | `SI8c the server-wide budget` | red |
| sign-in-sessions → Codes resist guessing | SI8e the budget is shared across the first admin's creation | `correlia_server/test/db/sign_in_guessing_test.dart` | `SI8e the budget is shared across the first admin's creation` | red |
| sign-in-sessions → The guessing budget counts every failed entry | SI8f the last charge and a correct entry at once | `correlia_server/test/db/sign_in_guessing_test.dart` | `SI8f the last charge and a correct entry at once` | red |
| sign-in-sessions → The guessing budget counts every failed entry | SI8g an out-of-shape entry is not charged | `correlia_server/test/db/sign_in_guessing_test.dart` | `SI8g an out-of-shape entry is not charged` | red |
| sign-in-sessions → Codes and tokens come only in a POST body | SI8d secrets only in a POST body | `correlia_server/test/e2e/sign_in_transport_e2e_test.dart` | `SI8d secrets only in a POST body` | red |
| sign-in-sessions → Codes and tokens come only in a POST body | SI8h a POST from the console | `correlia_server/test/e2e/sign_in_transport_e2e_test.dart` | `SI8h a POST from the console` | red |
| sign-in-sessions → Sign-in mail has its own setting | SI9 a configured server sends the code | `correlia_server/test/unit/access/sign_in_mail_config_test.dart` | `SI9 a configured server sends the code` | red |
| sign-in-sessions → Sign-in mail has its own setting | SI10 no setting | `correlia_server/test/unit/access/sign_in_mail_config_test.dart` | `SI10 no setting` | red |
| sign-in-sessions → Sign-in mail has its own setting | SI11 an unsafe setting stops startup | `correlia_server/test/unit/access/sign_in_mail_config_test.dart` | `SI11 an unsafe setting stops startup` | red |
| sign-in-sessions → Mail is sent safely and in bounded time | SI12 a failed send keeps the code out of the log | `correlia_server/test/e2e/sign_in_mail_e2e_test.dart` | `SI12 a failed send keeps the code out of the log` | red |
| sign-in-sessions → Mail is sent safely and in bounded time | SI12c the log tells limits from failures | `correlia_server/test/e2e/sign_in_mail_e2e_test.dart` | `SI12c the log tells limits from failures` | red |
| sign-in-sessions → Mail is sent safely and in bounded time | SI12d slow sends and an old queue | `correlia_server/test/e2e/sign_in_mail_e2e_test.dart` | `SI12d slow sends and an old queue` | red |
| sign-in-sessions → Mail is sent safely and in bounded time | SI12b a mail server without STARTTLS | `correlia_server/test/e2e/sign_in_mail_e2e_test.dart` | `SI12b a mail server without STARTTLS` | red |
| sign-in-sessions → Sessions live on the server | SI13 the session is not readable by the page | `correlia_server/test/db/sessions_test.dart` | `SI13 the session is not readable by the page` | red |
| sign-in-sessions → Sessions live on the server | SI14 the 21st session ends the oldest | `correlia_server/test/db/sessions_test.dart` | `SI14 the 21st session ends the oldest` | red |
| sign-in-sessions → Sessions live on the server | SI14b two installs on one host | `correlia_server/test/db/sessions_test.dart` | `SI14b two installs on one host` | red |
| sign-in-sessions → Sessions live on the server | SI15 a forged or altered secret | `correlia_server/test/db/sessions_test.dart` | `SI15 a forged or altered secret` | red |
| sign-in-sessions → Sessions expire | SI16 an idle session ends | `correlia_server/test/db/session_expiry_test.dart` | `SI16 an idle session ends` | red |
| sign-in-sessions → Sessions expire | SI16b a use whose write is held | `correlia_server/test/db/session_expiry_test.dart` | `SI16b a use whose write is held` | red |
| sign-in-sessions → Sessions expire | SI16e a use whose commit reply is lost | `correlia_server/test/db/session_expiry_test.dart` | `SI16e a use whose commit reply is lost` | red |
| sign-in-sessions → Sessions expire | SI17 use keeps a session alive, but not past 7 days | `correlia_server/test/db/session_expiry_test.dart` | `SI17 use keeps a session alive, but not past 7 days` | red |
| sign-in-sessions → Sessions expire | SI16f an expiry whose commit reply is lost | `correlia_server/test/db/session_expiry_test.dart` | `SI16f an expiry whose commit reply is lost` | red |
| sign-in-sessions → Old sessions and codes are deleted | SI40 deletion at the boundaries | `correlia_server/test/db/access_sweep_test.dart` | `SI40 deletion at the boundaries` | red |
| sign-in-sessions → Old sessions and codes are deleted | SI40b a sweep across several batches, interrupted | `correlia_server/test/db/access_sweep_test.dart` | `SI40b a sweep across several batches, interrupted` | red |
| sign-in-sessions → Session writes agree on the time | SI16c a touch that runs after the idle deadline | `correlia_server/test/db/session_expiry_test.dart` | `SI16c a touch that runs after the idle deadline` | red |
| sign-in-sessions → Session writes agree on the time | SI16g a touch that crosses the idle deadline | `correlia_server/test/db/session_expiry_test.dart` | `SI16g a touch that crosses the idle deadline` | red |
| sign-in-sessions → Session writes agree on the time | SI16d a sweep that read a session before a touch | `correlia_server/test/db/session_expiry_test.dart` | `SI16d a sweep that read a session before a touch` | red |
| sign-in-sessions → Sign-out ends the expected session | SI18 a kept cookie stops working | `correlia_server/test/db/sign_out_test.dart` | `SI18 a kept cookie stops working` | red |
| sign-in-sessions → Sign-out ends the expected session | SI18b a lost sign-in reply | `correlia_server/test/db/sign_out_test.dart` | `SI18b a lost sign-in reply` | red |
| sign-in-sessions → Sign-out ends the expected session | SI18c another account signed in before a recovered sign-out | `correlia_server/test/db/sign_out_test.dart` | `SI18c another account signed in before a recovered sign-out` | red |
| sign-in-sessions → Sign-out ends the expected session | SI19g the session ends while sign-out waits | `correlia_server/test/db/sign_out_test.dart` | `SI19g the session ends while sign-out waits` | red |
| sign-in-sessions → Sign-out ends the expected session | SI19 signing out without a session | `correlia_server/test/db/sign_out_test.dart` | `SI19 signing out without a session` | red |
| sign-in-sessions → Sign-out ends the expected session | SI19b sign-out and sign-in replies cross | `correlia_server/test/db/sign_out_test.dart` | `SI19b sign-out and sign-in replies cross` | red |
| sign-in-sessions → Sign-out ends the expected session | SI19c a remembered sign-out fails again | `correlia_server/test/db/sign_out_test.dart` | `SI19c a remembered sign-out fails again` | red |
| sign-in-sessions → Sign-out ends the expected session | SI19e a stale sign-out does not extend the new session | `correlia_server/test/db/sign_out_test.dart` | `SI19e a stale sign-out does not extend the new session` | red |
| sign-in-sessions → Sign-out ends the expected session | SI19h a sign-out races a touch at the idle deadline | `correlia_server/test/db/sign_out_test.dart` | `SI19h a sign-out races a touch at the idle deadline` | red |
| sign-in-sessions → Sign-out ends the expected session | SI19i a stream check reads a session as expired | `correlia_server/test/db/sign_out_test.dart` | `SI19i a stream check reads a session as expired` | red |
| sign-in-sessions → Sign-out ends the expected session | SI19f a sign-out finds its session expired | `correlia_server/test/db/sign_out_test.dart` | `SI19f a sign-out finds its session expired` | red |
| sign-in-sessions → Sign-out ends the expected session | SI19d a restore cannot make an old handle name a new session | `correlia_server/test/db/sign_out_test.dart` | `SI19d a restore cannot make an old handle name a new session` | red |
| sign-in-sessions → Sign-out checks the key and origin | SI19j a sign-out reaches a process on the old secret | `correlia_server/test/db/sign_out_test.dart` | `SI19j a sign-out reaches a process on the old secret` | red |
| sign-in-sessions → A sign-out names its installation | SI19k another installation on the same origin | `correlia_server/tool/demo/test/browser_sign_in_test.dart` | `SI19k another installation on the same origin` | red |
| sign-in-sessions → Calls carry the signed-in session handle | SI18d a tab whose cookie was replaced | `correlia_server/tool/demo/test/browser_console_session_test.dart` | `SI18d a tab whose cookie was replaced` | red |
| sign-in-sessions → Calls carry the signed-in session handle | SI18f two tabs, one stream connection and an account switch | `correlia_server/tool/demo/test/browser_sign_in_test.dart` | `SI18f two tabs, one stream connection and an account switch` | red |
| sign-in-sessions → Calls carry the signed-in session handle | SI18i two sign-ins at once | `correlia_server/tool/demo/test/browser_console_session_test.dart` | `SI18i two sign-ins at once` | red |
| sign-in-sessions → Calls carry the signed-in session handle | SI18g stream connections and handles | `correlia_server/test/e2e/session_header_e2e_test.dart` | `SI18g stream connections and handles` | red |
| sign-in-sessions → Calls carry the signed-in session handle | SI18j a missed notification | `correlia_flutter/test/session_follow_test.dart` | `SI18j a missed notification` | red |
| sign-in-sessions → Calls carry the signed-in session handle | SI18h a late reply for the old account | `correlia_server/tool/demo/test/browser_console_session_test.dart` | `SI18h a late reply for the old account` | red |
| sign-in-sessions → Calls carry the signed-in session handle | SI18e Back after sign-out | `correlia_server/tool/demo/test/browser_console_session_test.dart` | `SI18e Back after sign-out` | red |
| sign-in-sessions → Ending the current session through the API | SI22c a person ends their current session | `correlia_server/test/db/session_management_test.dart` | `SI22c a person ends their current session` | red |
| sign-in-sessions → People manage their own sessions | SI20 end another browser | `correlia_server/test/db/session_management_test.dart` | `SI20 end another browser` | red |
| sign-in-sessions → People manage their own sessions | SI21 end all others | `correlia_server/test/db/session_management_test.dart` | `SI21 end all others` | red |
| sign-in-sessions → People manage their own sessions | SI20b the browser label is derived | `correlia_server/test/db/session_management_test.dart` | `SI20b the browser label is derived` | red |
| sign-in-sessions → People manage their own sessions | SI22b the caller's session ends while the call waits | `correlia_server/test/db/session_management_test.dart` | `SI22b the caller's session ends while the call waits` | red |
| sign-in-sessions → People manage their own sessions | SI22 someone else's session | `correlia_server/test/db/session_management_test.dart` | `SI22 someone else's session` | red |
| sign-in-sessions → Admins end a person's sessions | SI23 an admin ends a person's sessions | `correlia_server/test/db/session_management_test.dart` | `SI23 an admin ends a person's sessions` | red |
| sign-in-sessions → Admins end a person's sessions | SI23b ending sessions races a code entry | `correlia_server/test/db/session_management_test.dart` | `SI23b ending sessions races a code entry` | red |
| sign-in-sessions → Admins end a person's sessions | SI24 a non-admin tries | `correlia_server/test/db/session_management_test.dart` | `SI24 a non-admin tries` | red |
| sign-in-sessions → Admins end a person's sessions | SI24b an admin targets their own ID | `correlia_server/test/db/session_management_test.dart` | `SI24b an admin targets their own ID` | red |
| sign-in-sessions → Secrets stay out of logs and pages | SI25 secrets do not leak | `correlia_server/test/e2e/sign_in_secrets_e2e_test.dart` | `SI25 secrets do not leak` | red |
| sign-in-sessions → Secrets stay out of logs and pages | SI25b child-server tests print no token | `correlia_server/test/e2e/sign_in_secrets_e2e_test.dart` | `SI25b child-server tests print no token` | red |
| sign-in-sessions → Secrets stay out of logs and pages | SI26 a malformed cookie is not echoed | `correlia_server/test/e2e/sign_in_secrets_e2e_test.dart` | `SI26 a malformed cookie is not echoed` | red |
| sign-in-sessions → Codes need the service secret | SI28 a missing or short secret | `correlia_server/test/e2e/service_key_e2e_test.dart` | `SI28 a missing or short secret` | red |
| sign-in-sessions → Codes need the service secret | SI28b two processes with different secrets | `correlia_server/test/e2e/service_key_e2e_test.dart` | `SI28b two processes with different secrets` | red |
| sign-in-sessions → Codes need the service secret | SI28d the secret from several sources | `correlia_server/test/e2e/service_key_e2e_test.dart` | `SI28d the secret from several sources` | red |
| sign-in-sessions → Codes need the service secret | SI28e a reset with another secret | `correlia_server/test/e2e/service_key_e2e_test.dart` | `SI28e a reset with another secret` | red |
| sign-in-sessions → Codes need the service secret | SI28c changing the secret | `correlia_server/test/e2e/service_key_e2e_test.dart` | `SI28c changing the secret` | red |
| sign-in-sessions → Codes need the service secret | SI28f a code entry inside the check interval | `correlia_server/test/e2e/service_key_e2e_test.dart` | `SI28f a code entry inside the check interval` | red |
| sign-in-sessions → The key check is created once and replaced only by the flagged reset | SI28j commands before the first start | `correlia_server/test/db/key_check_test.dart` | `SI28j commands before the first start` | red |
| sign-in-sessions → The key check is created once and replaced only by the flagged reset | SI28l a reset races the first start | `correlia_server/test/db/key_check_test.dart` | `SI28l a reset races the first start` | red |
| sign-in-sessions → The key check is created once and replaced only by the flagged reset | SI28k only the flagged reset replaces the row | `correlia_server/test/db/key_check_test.dart` | `SI28k only the flagged reset replaces the row` | red |
| sign-in-sessions → One console origin per installation | SI29 first starts that disagree | `correlia_server/test/e2e/console_origin_e2e_test.dart` | `SI29 first starts that disagree` | red |
| sign-in-sessions → One console origin per installation | SI29g a late matching read cannot restore readiness | `correlia_server/test/e2e/console_origin_e2e_test.dart` | `SI29g a late matching read cannot restore readiness` | red |
| sign-in-sessions → One console origin per installation | SI29f reset flags against each mismatch | `correlia_server/test/e2e/console_origin_e2e_test.dart` | `SI29f reset flags against each mismatch` | red |
| sign-in-sessions → One console origin per installation | SI29b a process that disagrees with an existing installation | `correlia_server/test/e2e/console_origin_e2e_test.dart` | `SI29b a process that disagrees with an existing installation` | red |
| sign-in-sessions → One console origin per installation | SI29c a restart on another port while a sign-out is pending | `correlia_server/tool/demo/test/browser_sign_in_test.dart` | `SI29c a restart on another port while a sign-out is pending` | red |
| sign-in-sessions → One console origin per installation | SI29d processes that agree | `correlia_server/test/e2e/console_origin_e2e_test.dart` | `SI29d processes that agree` | red |
| sign-in-sessions → One console origin per installation | SI29e an old-origin process between its checks | `correlia_server/test/e2e/console_origin_e2e_test.dart` | `SI29e an old-origin process between its checks` | red |
| sign-in-sessions → Every process keeps checking the service key | SI28g a quiet process across a rotation | `correlia_server/test/db/key_check_test.dart` | `SI28g a quiet process across a rotation` | red |
| sign-in-sessions → Every process keeps checking the service key | SI28h key-check reads fail | `correlia_server/test/db/key_check_test.dart` | `SI28h key-check reads fail` | red |
| sign-in-sessions → Every process keeps checking the service key | SI28i key checks while stream checks are busy | `correlia_server/test/db/key_check_test.dart` | `SI28i key checks while stream checks are busy` | red |
| sign-in-sessions → Secrets in the console | SI27 typed secrets are not kept | `correlia_flutter/test/sign_in_secrets_test.dart` | `SI27 typed secrets are not kept` | red |
| sign-in-sessions → Secrets in the console | SI27c where typed secrets may live and when they go | `correlia_server/tool/demo/test/browser_sign_in_test.dart` | `SI27c where typed secrets may live and when they go` | red |
| sign-in-sessions → Secrets in the console | SI27b reloading the first-admin page | `correlia_flutter/test/sign_in_secrets_test.dart` | `SI27b reloading the first-admin page` | red |
| workspace-tooling → Local passwords on a fresh clone | Fresh clone | `correlia_server/test/unit/tool/setup_passwords_test.dart` | `Fresh clone` | red |
| workspace-tooling → Local passwords on a fresh clone | WT4 an interrupted or competing setup | `correlia_server/test/unit/tool/setup_passwords_test.dart` | `WT4 an interrupted or competing setup` | red |
| workspace-tooling → Local passwords on a fresh clone | Existing file without a test section | tool/test/setup_test.dart | `a file without a test section fails naming file and section, unchanged` | green |
| workspace-tooling → Local passwords on a fresh clone | Existing file without a test service secret | `correlia_server/test/unit/tool/setup_passwords_test.dart` | `Existing file without a test service secret` | red |
| workspace-tooling → Child server startup survives a lost port | Port taken between pick and bind | `correlia_server/test/e2e/child_server_harness_e2e_test.dart` | `Port taken between pick and bind` | red |
| workspace-tooling → Child server startup survives a lost port | Ports lost after the origin is recorded | `correlia_server/test/e2e/child_server_harness_e2e_test.dart` | `Ports lost after the origin is recorded` | red |
| workspace-tooling → Child server startup survives a lost port | Port lost on every attempt | `correlia_server/test/e2e/child_server_harness_e2e_test.dart` | `port_lost_on_every_attempt_fails_after_three` | green |
| workspace-tooling → Child server startup survives a lost port | Startup fails for another reason | `correlia_server/test/e2e/child_server_harness_e2e_test.dart` | `Startup fails for another reason` | red |
| workspace-tooling → Interactive console check | Firing rows clear without a reload | n/a (user task 11.4) | person check, Windows browser | user |
| workspace-tooling → Interactive console check | Windows forwards the WSL demo through IPv6 loopback | n/a (user task 11.4) | person check, Windows browser | user |
| workspace-tooling → Interactive console check | A check-mode port is stolen | `correlia_server/test/e2e/enrichment_demo_server_test.dart`; `correlia_server/tool/demo/test/browser_enrichment_demo_test.dart` | Lost API port serves the final asset and the generated RPC uses that API; Real Flutter app uses localhost after an API retry and clears a live alert | green |
| workspace-tooling → Interactive console check | Served asset does not identify the owned API | `correlia_server/test/e2e/demo_run_process_test.dart` | `Served asset does not identify the owned API` | red |
| workspace-tooling → Interactive console check | An interactive fixed port is occupied | `correlia_server/test/e2e/enrichment_demo_e2e_test.dart` | interactive fixed port collision does not touch the listener | green |
| workspace-tooling → Interactive console check | Serve a run-owned console in development only | `correlia_server/test/e2e/demo_run_process_test.dart` | `Serve a run-owned console in development only` | red |
| workspace-tooling → The demo signs in like a person | WT1 the demo's reads need its session | `correlia_server/tool/demo/test/demo_sign_in_test.dart` | `WT1 the demo's reads need its session` | red |
| workspace-tooling → The demo signs in like a person | WT1b the headless browser test signs in | `correlia_server/tool/demo/test/demo_sign_in_test.dart` | `WT1b the headless browser test signs in` | red |
| workspace-tooling → The demo signs in like a person | WT2 the interactive demo tells the owner how to sign in | `correlia_server/tool/demo/test/demo_sign_in_test.dart` | `WT2 the interactive demo tells the owner how to sign in` | red |
| workspace-tooling → The demo signs in like a person | WT2b the demo sink and cookies of other hosts | `correlia_server/tool/demo/test/demo_sign_in_test.dart` | `WT2b the demo sink and cookies of other hosts` | red |
| workspace-tooling → The demo signs in like a person | WT1c the demo loses its web port after the first admin | `correlia_server/tool/demo/test/demo_sign_in_test.dart` | `WT1c the demo loses its web port after the first admin` | red |
| workspace-tooling → The demo signs in like a person | WT3 a foreign listener gets no cookie | `correlia_server/tool/demo/test/demo_sign_in_test.dart` | `WT3 a foreign listener gets no cookie` | red |

The test name is the scenario name unless the row says otherwise. Browser tests live in `correlia_server/tool/demo/test/` and run in the existing `chrome` CI job. Every `withServerpod` test names its tier tag. Tests read only fixtures and shipped files, never README, `docs/` or other prose, and use injected clocks, completers and test hooks, never sleeps.

## 1. Decision records

- [x] 1.1 Write ADR 0045 (people's accounts and sessions; supersedes 0009 in part) and carry C4, C5, C6, C10 and C31 in it. Verify: the file exists, the ADR index in `openspec/architecture.md` lists it as in force, and each of the five facts is stated in the ADR's own words.
- [x] 1.2 Write ADR 0046 (method access; supersedes 0044 in part) and carry C1, C12, C13, C24, C30 and C33 to C37 in it. C12's table of what a local program can do with each thing it holds goes into the ADR and the sign-in and bundle docs. Verify: the file exists, the index lists it, each fact is stated, and `mise exec -- openspec validate --strict` passes.

## 2. Assumption checks

Each task settles one assumption before the first task that relies on it. A disproved assumption stops the dependent work and goes to the owner as design drift.

- [x] 2.1 Verify A1: in a throwaway test against Serverpod 4.1.0, throw the refusal exception from a wrapped connector's `call` and read the RPC status and the stream open's message type. Record the result in the task's commit message.
- [x] 2.2 Verify A2 and A4: run a request with and without an `Authorization` header and with a cookie, check which credential Serverpod reads and how it refuses an `Origin` outside the list; set and clear a cookie with `session.setResponseCookie` (HttpOnly, SameSite=Strict, no Secure) and read the response headers.
- [x] 2.3 Verify A3: add the `mailer` package in a scratch package on the pinned SDK and send through STARTTLS, TLS and plain SMTP to a local test server with a short timeout and a self-signed certificate that must be refused.
- [x] 2.4 Verify A6: add a Relic middleware to the API and web servers and show it runs before authentication, dispatch and the WebSocket upgrade, and can answer a CORS preflight.
- [x] 2.5 Verify A7: build Serverpod through the base constructor with a subclass of the generated `Endpoints` and show an RPC and a stream dispatch through the wrapped connector map.
- [x] 2.6 Verify A8: read the embedded cluster's `postmaster.pid` from a started test cluster and confirm it names the data directory, port and socket directory.
- [x] 2.7 Verify A9: call an endpoint with `logSessions => false` and a secret-shaped argument, then search the stored session log and the query log for that value.
- [x] 2.8 Verify A10: with an `IOOverrides` bind hook installed, start the API, web and Insights servers and record every bind address the hook sees.
- [x] 2.9 Verify A11: start the pinned Mailpit with a password file, a shared network namespace and no volume, and check that the inbox needs the password and that its log holds no message body.
- [x] 2.10 Verify A12: declare the planned unique, non-unique, composite and nullable-unique indexes and a `ByteData` column in a scratch model, then compare the indexes of a fresh database and a migrated one.
- [x] 2.11 Verify A19: declare an RPC with two nullable `String?` parameters, call it with one argument missing from the body, and confirm the method receives `null` rather than the decoder refusing the call. If it fails, plan the request adapter that design A19 names.
- [x] 2.12 Verify A13: log the endpoint and method names that the authentication handler sees for an RPC and a stream, and count how often it runs per session.
- [x] 2.13 Verify A14: open a second pool to the embedded database with its own size, statement timeout and connection wait, using the credentials Serverpod uses.
- [x] 2.14 Verify A15: load the config and passwords through Serverpod's loader with the passwords file, `SERVERPOD_SERVICE_SECRET` and `SERVERPOD_PASSWORD_serviceSecret` set in turn, and record the precedence.
- [x] 2.15 Verify A16: call a stream method with a plain `String` argument from the generated Flutter web client, close it, and open the next one on a fresh connection.
- [x] 2.16 Verify A17: hold `/startupz` and `/readyz` at 503 with a custom health indicator and read its name in both responses.
- [x] 2.17 Measure A18 (does not block other work): on the access pool and the main pool, with `client_connection_check_interval` set, drop a client while its backend waits on a lock and while it runs a statement, and record when the backend ends. The numbers feed MA20e and MA20f.

## 3. Data model

- [x] 3.1 Write failing db tests for the new tables in `correlia_server/test/db/people_test.dart` and `key_check_test.dart`: a fresh and a migrated database have the same tables and indexes, including the person, code, session, claim and `access_event` tables and the one-row key-check table with its rotation counter, writer id, `console_origin` and `installation_id` (32 lowercase hex, written once with the row). Sessions carry their handle and `subject_session_id` where the design names it. The indexes serve lookups by address, by session secret digest, by handle, by person and by expiry, and stay index-only at 1,000 teams, 20,000 people and 50 teams per person, which an `EXPLAIN` check in the test shows.
- [x] 3.2 Add the Serverpod models and the migration with `serverpod create-migration`; verify 3.1 passes and `mise run check` reports the generated code current.

## 4. Method access and the request path

- [ ] 4.1 Write the first access test, `method_access_fixture_e2e_test.dart`, before any rule exists: it starts the real entry point, reads every generated RPC and stream method from the running server, and compares each against an independent fixture table of expected answers per caller (no session, viewer, operator, admin, machine, local). A method the fixture names but the server lacks fails, and a generated method missing from the fixture fails. Verify it fails today for the right reason, then keep it red until 4.3.
- [ ] 4.2 Write failing tests for the access check, the call order, the transport answers, process roles and startup, and the refused-call writes (rows for `unit/access/access_check_test.dart`, `access_order_e2e_test.dart`, `access_answers_e2e_test.dart`, `access_roles_e2e_test.dart`, `access_lookup_test.dart`). The refused-call writes need the people, session and code methods, so their test is task 8.5.
- [ ] 4.3 Implement `methodAccess`, `AccessCheck.decide` with one `(caller, action, resource)` entry point that change 2 can wrap, the wrapped connectors with default refusal, and the call order of D10 including the sign-out branch (shape check, then write place, then cookie session). Verify the 4.1 and 4.2 rows turn green.
- [ ] 4.4 Write failing tests for loopback binds and the Host and Origin filter (`loopback_bind_test.dart`, `host_origin_e2e_test.dart`), then implement the bind hook that refuses a non-loopback bind before it happens and the Relic filter. Migrate the bind diagnostics in `child_server_test.dart`, `child_server_harness_e2e_test.dart` and `shutdown_e2e_test.dart` from the operating-system strings to the new bind lines. Verify the rows turn green. The real-browser rows of `browser_access_test.dart` (MA10d, and MA10h, MA10j and MA10k of 4.5) need a code from the run's catcher and the sign-in page, so task 9.3 writes them.
- [ ] 4.5 Write failing tests for the console origin settings and start checks (`console_origin_e2e_test.dart`: canonical origins, `console_origin_port`, `console_origin_bind`, `console_api_host`, the served `/assets/assets/config.json`), then implement them. Remove the demo's own config write at `correlia_server/tool/demo/private_server.dart:85-88` in the same task. Verify the rows turn green.
- [ ] 4.6 Write failing tests for process roles and health (`roles_e2e_test.dart`, `health_e2e_test.dart`): one web-serving process per installation, a further api process with its web server off, and the health indicator that names the access checks. Implement them and verify the rows turn green. The setup run of `Subsystem still starting` and the PR rows need the key check and the first-admin setup, so group 5 adds them to `health_e2e_test.dart`.
- [ ] 4.7 Write failing tests for machine credentials, local tools and the session header (`machine_credentials_e2e_test.dart`, `local_tools_access_e2e_test.dart`, `session_header_e2e_test.dart`), then implement the incident header filter and actor of D19, the local rule and the header comparison. Change the incident operator e2e test's missing-credential assertion to the person path's 401. Verify the rows turn green. The tab rows SI18d, SI18i, SI18h and SI18e need real browser tabs, so task 9.3 writes them in `browser_console_session_test.dart`; SI18j is a widget test, so task 9.2 writes it in `session_follow_test.dart`.

## 5. Service key, key check and setup

- [ ] 5.1 Write failing tests for the service secret, the key check, the recorded origin and the installation id (`service_key_e2e_test.dart`, `key_check_test.dart`): the bootstrap advisory lock, creation once, the plain and flagged resets, `--accept-new-console-origin`, the periodic check with its mismatch generation, and the same-query origin compare.
- [ ] 5.2 Implement them and verify the 5.1 rows turn green.
- [ ] 5.3 Write failing tests in `correlia_server/test/unit/tool/setup_passwords_test.dart` and update `tool/test/setup_test.dart` for `serviceSecret`: setup creates each file atomically, never leaves a half-written file, and keeps an existing one. Implement and verify green.

## 6. Sign-in codes and mail

- [ ] 6.1 Write failing tests for code requests, limits, entry, guessing, the guessing budget and the POST-only transport (`sign_in_codes_test.dart`, `sign_in_limits_test.dart`, `sign_in_guessing_test.dart`, `sign_in_transport_e2e_test.dart`).
- [ ] 6.2 Implement codes, limits and the guessing budget with the lock order of D18; verify the 6.1 rows turn green.
- [ ] 6.3 Write failing tests for the mail setting, the SMTP client and the mail queue (`sign_in_mail_config_test.dart`, `sign_in_mail_e2e_test.dart`) against a run-owned test SMTP server, then implement them and verify green. Codes never appear in logs.

## 7. Sessions, sign-out and streams

- [ ] 7.1 Write failing tests for sessions, expiry, the sweep and the shared clock (`sessions_test.dart`, `session_expiry_test.dart`, `access_sweep_test.dart`), then implement them and verify green. Add the C3 doc comment on `sessionCookie` in `correlia_server/lib/src/access/session_cookie.dart`.
- [ ] 7.2 Write failing tests for sign-out (`sign_out_test.dart`, `sign_out_installation_e2e_test.dart`): the expected session and installation, the shape check before any database work, the key and origin compare, and `otherInstallation`. Implement them and verify green.
- [ ] 7.3 Write failing tests for session management (`session_management_test.dart`), then implement `sessions.listMine`, `end`, `endAllOthers` and the admin's `people.endSessions`; verify green.
- [ ] 7.4 Write failing tests for open streams (`session_watch_test.dart`, `stream_limits_test.dart`), then implement the session watch, the delivery gate and the stream limits; verify green.
- [ ] 7.5 Write failing tests for access admission and deadlines (`access_admission_test.dart`, including MA20g with its barrier after the first key read and before any person or session lock), then implement the access pool and admission of D28; verify green.
- [ ] 7.6 Write failing tests that secrets stay out of logs and pages (`sign_in_secrets_e2e_test.dart`) with a positive logged-session control, then implement the logging boundaries of D27; verify green.

## 8. People and the first admin

- [ ] 8.1 Write failing tests for roles, invitation, role change, removal, the last admin and the people list (`people_test.dart`), then implement them; verify green.
- [ ] 8.2 Write failing tests for the first-admin token and claim (`first_admin_token_test.dart`, `first_admin_token_e2e_test.dart`, `first_admin_claim_test.dart`), including the `fa1.` token form and malformed tokens, then implement them; verify green.
- [ ] 8.3 Write failing tests for the server commands (`people_commands_e2e_test.dart`, `people_commands_database_e2e_test.dart`): database classification, the service key, bounded work and the commit outcome. Implement them and verify green.
- [ ] 8.4 Write failing tests for the access log (`access_events_test.dart`), then implement it; verify green.
- [ ] 8.5 Write failing tests for what a refused or failed call may write (`refused_call_writes_test.dart`: MA22, MA22b, MA22c), then make them pass; verify green.

## 9. Console pages

- [ ] 9.1 Write failing widget tests for the sign-in and first-admin pages and their layout at 1440, 390 and 320 pixels in light and dark (`sign_in_page_test.dart`, `first_admin_page_test.dart`, `sign_in_layout_test.dart`), following the approved screen design. Implement the pages and verify green.
- [ ] 9.2 Write failing widget tests for the console start, the access states, the signed-in bar, the pending sign-out, the tab following the browser's session (including SI18j, moved here from 4.7) and the secrets in the console (`console_session_start_test.dart`, `console_access_states_test.dart`, `session_bar_test.dart`, `pending_sign_out_test.dart`, `session_follow_test.dart`, `sign_in_secrets_test.dart`). Implement them, including the recovery rounds, the address refresh with its own abort, and the damaged-key repair. Verify green.
- [ ] 9.3 Write failing browser tests (`browser_sign_in_test.dart`, `browser_console_session_test.dart`, `browser_access_test.dart`) for the real-browser rows, including method-access MA10d, MA10h, MA10j and MA10k moved here from 4.4 and 4.5 and sign-in-sessions SI18d, SI18i, SI18h and SI18e moved here from 4.7, then make them pass against the real server; verify green in the `chrome` job.

## 10. Existing callers

- [ ] 10.1 Move every caller listed under "Existing callers" in the design: anonymous readers sign in first through a test helper, `alertConsole.wakeUps` callers pass the handle, the worker case expects 404 and `endpointNotFound`, refusal shapes follow D31, `Endpoints()`-built tests sign in, the logging controls sign in, and the Icinga2 stream fixture records the key check. Verify: the full `mise run test:all` passes and no security assertion was dropped without its replacement.
- [ ] 10.2 Update the incident operator, change-feed and rule-simulator rows (`incident_operator_person_e2e_test.dart`, `incident_console_e2e_test.dart`, `incident_operator_race_e2e_test.dart`, `live_feed_e2e_test.dart`, `incident_console_feed_test.dart`, `rule_simulator_rpc_test.dart`, `icinga2_stream_status_test.dart`) red first, then green.
- [ ] 10.3 Re-run the 56 unchanged rows marked green in the test map and confirm each still passes after 10.1.
- [ ] 10.4 Update the runnable docs and the Purpose lines that the design names, and add the session recovery instructions. Verify with the pre-review sweep (12.2).

## 11. Demo, bundle and the interactive check

- [ ] 11.1 Write failing tests for the demo's sign-in (`demo_sign_in_test.dart`, `demo_run_process_test.dart`, `child_server_harness_e2e_test.dart`): the run-owned sink on `127.0.0.1` and `[::1]`, both printed addresses, the cookie hosts, one console origin and a kept web port. Implement them and verify green.
- [ ] 11.2 Write failing evaluation tests (`tool/evaluation/test/sign_in_mail_test.dart`, `restore_sessions_test.dart`, `network_test.dart`, `credentials_test.dart`, `lifecycle_test.dart`, `upgrade_test.dart`) for the mail catcher, the inbox password, the three loopback ports and a restore without sessions. Implement them and verify green.
- [ ] 11.3 [evidence] Run the real console against a real server and its embedded Postgres, with Mailpit in Docker as the mail catcher, sign in with a mailed code, and take screenshots of the sign-in, code and first-admin pages and the signed-in bar at wide and narrow widths in light and dark. Put each next to the matching screen of the approved design and list every difference. Stop the Mailpit container and delete scratch files afterwards. → evidence/screens.md
- [ ] 11.4 [user] The owner runs the interactive demo, signs in with a code read from the sink at a printed address (from Windows through `http://[::1]:<port>`), checks the firing rows, presses Enter and sees them clear without a reload. The owner also checks the screenshots in 11.3 against the approved design.

## 12. Load, sweep and carried constraints

- [ ] 12.1 Write the load test under `correlia_server/test/load/` for sign-in, lookups, the sweep and the reset at the design load (20,000 people, 1,000 tabs, 2,000 sign-ins an hour, about 600,000 recently ended sessions), and record its numbers. It runs manually, never in the default loop. Run the gaming load check first and run nothing else heavy at the same time.
- [ ] 12.2 Run the pre-review sweep: read the changed docs and the Icinga2 setup section against the specs (the IS1 and setup-item rows), search the change for codes, tokens and session secrets in logs, check that no committed file names the private design folder, its path or its author, and run the analyzer on every changed Dart file. Fix what it finds before the pre-ship review.
- [ ] 12.3 Check that each carried constraint with a spec destination is stated in the requirement the design names: C2, C7, C8, C9, C11, C14, C15, C16, C17, C17b, C17c, C18, C19, C20, C21, C22, C22b, C22c, C22d, C22e, C22f, C22g, C22h, C23, C23b, C25, C25b, C26, C27, C27b, C27c, C28, C32 and C38. C3 is checked by 7.1, and the ADR constraints by 1.1 and 1.2.
- [ ] 12.4 Run `mise run check` and `mise run test:all`, and confirm every test map row is green or ticked by its user task.

## Workflow follow-up

- The owner gives the build OK through Ormy before group 1 starts.
- Pre-ship review, then the PR with the review requests the project's rules require.
- Archive on the branch before the PR is reported ready. The owner merges.
