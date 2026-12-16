# 0043. Keep exact incident history for console reads

- Status: accepted (2026-12-15)
- Extends: [0017](0017-alert-and-incident-state-model.md), [0039](0039-incident-storage-and-lifecycle.md), [0040](0040-incident-batch-commit.md) and [0042](0042-incident-operator-actions.md).
- Chosen by: user (change `read-only-incident-console`).

## Decision

The existing writer records the last observed reopen and the preceding observed resolve when it reopens an incident. Activity keeps its recorded time, which is not an observed event time. The writer also records each new membership departure's kind, the immediate destination for a move, and a merge's moved-member count. A subsequent move cannot change the prior source's destination. Old records keep their missing values; do not reconstruct them from activity times, later memberships, or raw events.

First placement sets an immutable incident-local version on a member. A later sort change sets a separate version, including when a move reactivates a departed row. New placements do not invalidate a page through an earlier set of members. A reorder within that set requires a new read. No read adds a writer lock or changes incident decisions, output copies, or retention.

Last change is the recorded time of the latest visible incident version. Select
the version from an index over an explicit list of activity kinds, not by
ranking activity timestamps: a clock can move backwards. Manual links count;
notes and internal activity do not. Classify each new incident activity kind
before using it in the console. Change the visibility predicate and its index
together if the kind is visible. Use separate indexed activity evidence for
previous reopens without using recorded activity time as observed time.

## Upgrade

Stop all Correlia processes before applying schema step 0026. Restart only upgraded binaries. The processor fence rejects the old marker on pending work changes, and the operator receipt check rejects commits without the current operator writer marker. This does not replace the stopped-process upgrade. There is no data rewrite or mixed-version support.
