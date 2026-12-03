# Tasks

## Test map

Paths in this table are relative to `correlia_server/`.

| Requirement | Scenario | Test file | Test name | State |
|---|---|---|---|---|
| Publish correlation rules with the ingest configuration | Publish and restore a correlation section | `test/db/correlation_publication_test.dart` | publishes and restores while retaining an old raw pin | green |
| Publish correlation rules with the ingest configuration | Stale or omitted expectation for a rule edit | `test/db/correlation_publication_test.dart` | guards correlation additions edits and removals | green |
| Publish correlation rules with the ingest configuration | Exact restart with no rules | `test/unit/ingest/bootstrap_test.dart` | empty correlation preserves existing snapshot bytes | green |
| Publish correlation rules with the ingest configuration | Explicit defaults canonicalize | `test/db/correlation_publication_test.dart` | explicit defaults and label order preserve snapshot identity | green |
| Publish correlation rules with the ingest configuration | Invalid rule blocks publication | `test/db/correlation_publication_test.dart` | invalid correlation cannot activate | green |
| Select every eligible rule in priority order | Overlapping rules with a priority tie | `test/unit/correlation/rules_test.dart` | selects all eligible rules by priority then file order | green |
| Select every eligible rule in priority order | Higher-priority rule cannot produce a group | `test/unit/correlation/rules_test.dart` | missing grouping does not suppress later rules | green |
| Hash a structured group key | ID-1 delimiter-bearing tuples | `test/unit/correlation/rules_test.dart` | ID-1 distinguishes delimiter-bearing tuples | green |
| Hash a structured group key | A group-by edit changes the computed key | `test/unit/correlation/rules_test.dart` | reevaluating an earlier grouping keeps its key | green |
| Hash a structured group key | An identity component is stored as a digest | `test/unit/correlation/rules_test.dart` | distinguishes digest form from inline digest text | green |
| Hash a structured group key | Long values share the same visible prefix | `test/unit/correlation/rules_test.dart` | display truncation does not truncate identity | green |
| Group without topology data | Same service across two hosts | `test/unit/correlation/rules_test.dart` | same service groups across hosts | green |
| Group without topology data | Group by a selected label set | `test/unit/correlation/rules_test.dart` | label-set keys ignore other labels and map order | green |
| Group without topology data | Missing host or service | `test/unit/correlation/rules_test.dart` | host-only event reports missing service | green |
| Group without topology data | A present empty label is not missing | `test/unit/correlation/rules_test.dart` | empty and missing labels have different outcomes | green |
| Group without topology data | Separate namespaces unless explicitly shared for grouping | `test/unit/correlation/rules_test.dart` | helpers scope by namespace unless allowed to share | green |
| Group without topology data | An explicit selector supplies a host value | `test/unit/correlation/rules_test.dart` | explicit instance label supplies host identity | green |
| Count threshold contributions per rule | An active alert updates without adding a member | `test/unit/correlation/policy_test.dart` | stable fingerprint and distinct applied event IDs | green |
| Count threshold contributions per rule | Hosts are distinct by namespace and unknown hosts add zero | `test/unit/correlation/policy_test.dart` | distinct hosts are scoped by namespace and missing adds none | green |
| Count threshold contributions per rule | Recovery, stale event and duplicate cannot inflate the count | `test/unit/correlation/policy_test.dart` | no new contribution for recovery stale or duplicate | green |
| Count threshold contributions per rule | Crossing at, above, and while already over the threshold | `test/unit/correlation/policy_test.dart` | crossing requires rising from below threshold | green |
| Count threshold contributions per rule | The count drops below and recrosses | `test/unit/correlation/policy_test.dart` | a later increase can recross | green |
| Fence configuration publishers that do not understand correlation rules | An older publisher attempts to erase correlation rules | `test/db/correlation_publication_test.dart` | publisher version three cannot remove correlation | green |
| Fence configuration publishers that do not understand correlation rules | The current publisher changes the configuration | `test/db/correlation_publication_test.dart` | publishes and restores while retaining an old raw pin | green |
| An optional cap limits admission of new members | COR-5 uncapped policy keeps admitting | `test/unit/correlation/policy_test.dart` | uncapped admission is independent of observed age | green |
| An optional cap limits admission of new members | COR-5 cap boundary and active-member exemption | `test/unit/correlation/policy_test.dart` | cap expires at the nanosecond boundary only for new members | green |
| An optional cap limits admission of new members | Only observed time is an input | `test/unit/correlation/policy_test.dart` | observed time controls admission | green |
| An optional cap limits admission of new members | Invalid cap | `test/unit/correlation/policy_test.dart` | rejects invalid caps with their field path | green |
| Evaluate policy from the supplied rule version | Two versions of one rule give their own admission answers | `test/unit/correlation/policy_test.dart` | same rule ID uses each supplied admission policy | green |
| Evaluate policy from the supplied rule version | An edited or removed rule's earlier version still answers | `test/db/correlation_publication_test.dart` | earlier policy crosses after rule replacement or removal | green |
| Preview correlation on the simulated final event | An enrichment changes the correlation decision | `test/unit/simulator/correlation_simulation_test.dart` | group reads simulated matcher output | green |
| Preview correlation on the simulated final event | Stored event was enriched under a different snapshot | `test/db/rule_simulator_rpc_test.dart` | active preview groups current enrichment and preserves stored evidence | green |
| Preview correlation on the simulated final event | No opt-in keeps the existing result | `test/db/rule_simulator_rpc_test.dart` | existing RPC callers see no correlation fields | green |
| Preview correlation on the simulated final event | Draft validation rejects unknown or oversized input | `test/db/rule_simulator_test.dart` | invalid correlation draft fails before matcher evaluation | green |
| Preview correlation on the simulated final event | An empty active or draft section has no rules | `test/db/rule_simulator_rpc_test.dart` | empty active and draft sections report their source | green |
| Show the decisions without reading incident state | More than one rule selects a group | `test/unit/simulator/correlation_simulation_test.dart` | preview retains multiple groups with policy in order | green |
| Show the decisions without reading incident state | A group field is missing | `test/unit/simulator/correlation_simulation_test.dart` | missing selector appears without blocking later rules | green |
| Show the decisions without reading incident state | Optional evaluation time expires during a preview | `test/unit/simulator/correlation_simulation_test.dart` | cutoff preserves completed decisions only | green |
| Show the decisions without reading incident state | The matcher stage spent the regex budget | `test/unit/simulator/correlation_simulation_test.dart` | exhausted matcher regex allowance carries into correlation | green |
| Show the decisions without reading incident state | The matcher stage stopped before correlation | `test/unit/simulator/correlation_simulation_test.dart` | matcher cutoff and baseline bound leave correlation not attempted | green |
| Show the decisions without reading incident state | Distinct-host rule without a host value | `test/unit/simulator/correlation_simulation_test.dart` | matching group explains missing distinct-host contribution | green |
| Show the decisions without reading incident state | Preview leaves durable state untouched | `test/db/rule_simulator_rpc_test.dart` | stored draft preview writes no durable state | green |
| Expose correlation preview in the existing simulator CLI | Preview published or draft correlation from the CLI | `test/unit/tool/simulate_cli_test.dart` | prints active and draft correlation in text and JSON | green |
| Expose correlation preview in the existing simulator CLI | Oversized draft file fails before calling the server | `test/unit/tool/simulate_cli_test.dart` | rejects oversized correlation draft before RPC | green |

## 1. Record incident constraints

- [x] 1.1 Record ADR 0037 and update the architecture index and group-lock description. Carry C2, C3, C4, C7, C8 and C10; verify the links and `mise exec -- openspec validate correlation-rules-and-group-keys --strict`.
- [x] 1.2 Verify the COR-5, D28, D30 and D37 planning updates match ADR 0037. Leave full incident acceptance and recorded replay at M3 close.

## 2. Implement correlation rules and policy

- [x] 2.1 Write and observe red for `test/unit/correlation/rules_test.dart` and `policy_test.dart`. Cover ID-1, helper and priority behavior, the counting policy and all observed-time boundaries. Include a group-key golden vector and rejection of an integer cap above 2147483647.
- [x] 2.2 Implement the typed document, separate selector catalog, structured digest and selection, cap and contribution policies. Carry C1 and C9. Prove the new unit tests pass; rerun the matcher condition tests if extracting shared code.
- [x] 2.3 Document rule syntax, bounds, selector examples for Icinga2 and Alertmanager, and the difference between contribution and state. Run the exact config examples in the rule tests.

## 3. Publish and fence snapshots

- [x] 3.1 Write and observe red for the correlation DB and bootstrap compatibility tests. Prove rejected publications preserve the active snapshot, restoration leaves pins unchanged, and the startup runtime copy preserves the correlation snapshot ID.
- [x] 3.2 Carry C6: add the section under the existing CAS guard and schema step 20 to fence old publishers. Migrate version-3 fixtures in decoder dispatch, matcher reserved label, ingress e2e, secret-store e2e and fileless worker tests. Leave historical steps at their historical versions. Verify with the focused publication, bootstrap and affected caller tests.
- [x] 3.3 Update offline upgrade and rollback instructions for publisher version 4, with config examples. Verify the documented publisher state transitions against the DB tests.

## 4. Extend the existing simulator and CLI

- [x] 4.1 Write and observe red for the unit, RPC, read-only and CLI scenarios in the test map. Use manual time and regex control for budget cases, never elapsed-time assertions or sleeps.
- [x] 4.2 Extend the RPC and regenerate its client, model classes and test bindings. Evaluate the preview after matcher simulation, using the same evaluator and existing budgets. Carry C5. Distinguish missing matcher rules from missing correlation rules in opted-in results only. Verify the unit and RPC scenarios and re-run matcher and query simulator callers.
- [x] 4.3 Add CLI flags and render the typed preview with the existing escaping and limits. Verify text and JSON, active and draft, local oversize refusal, and the existing CLI tests. Document an invocation and its expected trace.

## Workflow follow-up

- Run Claude pre-ship review. Ship and watch the PR without merging it. Archive the change on the PR branch after code CI and review settle; validate the archive.
