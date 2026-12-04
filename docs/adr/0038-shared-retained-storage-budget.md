# 0038: Shared retained storage budget

- Status: Accepted
- Refines: [0016](0016-durable-staged-pipeline.md), [0035](0035-durable-queue-operations.md)

## Context

A healthy pipeline can drain the inbox and deliver every output while retained payloads keep growing. A cached database-size sample alone does not account for new writes between samples or writes still owed to accepted work.

## Decision

Correlia uses one transactional account for raw bodies, canonical event payloads and every retained output copy. The watermark on `disk_budget_bytes` limits their total plus a 16 MiB completion allowance for each pending raw row. A new charge can reach the watermark but cannot cross it. Correlia keeps the account even when no storage budget is configured.

Admission also checks the latest database-size sample, the committed payload writes since the sample began, the outstanding completion allowances and the proposed new charge. Deletes do not reduce that projection until a new measurement reflects them. This is a forecast, not a physical disk quota. Indexes, WAL, free pages and unrelated writes can affect physical usage independently of the payload account.

The pipeline replaces an allowance with committed downstream bytes in the same transaction. On failure it releases only the allowance. Explicit raw replay reserves a new allowance without charging the body again. If it cannot reserve, it reports storage pressure and leaves the failure, expiry and audit history unchanged. Delivery replay is unchanged.

The output backlog policy from ADR 0035 still governs queued, delivering and dead work per output. Acknowledgement releases backlog capacity, but the shared account charges that copy until retention removes it. A discretionary overflow notice must fit the shared budget as well as its outputs' backlog limits. The overflow episode remains visible even when the notice cannot fit.

## Upgrade

Stop all Correlia writers before the storage seed, including API replicas, workers and combined roles. The schema step counts existing payloads in place and seeds allowances only for pending raw rows. It preserves IDs, receipts, timestamps and expiry eligibility. The seed and schema version commit together. The scan consumes maintenance time proportional to the retained inventory and does not copy payloads.

If the installation is above its watermark after the seed, new work pauses and protected status reports pressure. Accepted work and retention continue under their existing rules. Correlia does not reclaim protected work early to make room. Mixed versions and downgrade are unsupported.
