# 0037. Correlation rules and admission caps

- Status: accepted (2026-12-03); observation counting extended by [0039](0039-incident-storage-and-lifecycle.md)
  (the count continues after a reopen)
- Date: 2026-12-03
- Supersedes: [0017](0017-alert-and-incident-state-model.md)'s uniqueness and lookup of an open incident per group. Its state ownership and lock protocol remain in force.
- Chosen by: user (item 295, 2026-12-03).

## Context

A rule can select a group before Correlia has incident state. The rules must define stable keys and policy without implying that evaluation alone writes membership. An incident can represent an ongoing problem for as long as any of its alerts remain active. Some broad rules also need to stop accepting new alerts into an older incident.

## Decision

Select every eligible rule, at most one group per rule. Priority sets evaluation and display order only (D28). Use an ordered, typed tuple and a SHA-256 digest for the group key. Use separate display parts and never hash cropped text. The group address is `(tenant, rule ID, group digest)`; it excludes priority and revision.

Open incidents keep their group keys and opening rule versions when the rules change (D30). The opening version also supplies each incident's threshold, host selector and cap. New group selection uses the rules the evaluator receives. Removing a rule stops selection for newly evaluated events; recoveries still follow recorded memberships. Renaming a rule ID creates a distinct rule identity.

There is no cap or quiet period by default (D37). An optional cap measures the age from the opening observed time to a new alert's observed time. At or after that age, the incident does not admit new alerts. A new matching alert opens or joins a linked successor. The earlier incident stays open while a member is active, and repeated firing observations of an active member do not move it to the successor. Automatic resolution requires all members of that incident to clear. D6 manual close is unchanged.

An incident that stops admitting new members never resumes admission, even if a later-processed observation was observed before the deadline. The lifecycle writer reads the admitting incident under the existing group lock. It records admission closure under the same lock when it replaces that incident with a successor. Predecessor and successor retain the same group lock key. A persisted admission marker permits a partial unique index over incidents that are open and admitting. Several incidents may be open for one group, but at most one may admit new members.

Per-rule thresholds count distinct active fingerprints, distinct namespace/host pairs among active members, or distinct applied firing event IDs assigned to the incident from opening until it resolves or closes (D4). An admission cap does not reset that count. This change returns contribution identities, upward threshold crossings and cap decisions. It does not write membership, end incidents or decide what to publish.

## Consequences

`incident-state-and-lifecycle` must decide what a crossing or re-crossing does, whether an alert re-firing after all members have cleared reopens the incident, and whether a recovered former member re-firing while its incident is still open rejoins or counts as new. It must also decide how a subsequent observation from a current member behaves when a published rule edit computes a different key. None of these questions changes how this PR computes keys or policy.

Capped groups can accumulate open predecessors while their members stay active. Observation contribution history can grow for the life of an incident. Before implementing those writes, bound or justify retained state, find active memberships by alert without scanning predecessors, and show that counting does not add a per-event history scan under the group lock (COR-6).

The opt-in preview shares the simulator's regex allowance and optional cutoff. The later correlation pipeline must choose its own budget and failure handling. It must not silently skip a rule and lose a candidate membership. Update the simulator specification then so preview outcomes agree with pipeline outcomes under the chosen semantics.
