# 0041: Retryable webhook refusals

- Status: Accepted
- Date: 2026-12-13
- Supersedes: the inbox HTTP status in [0016](0016-durable-staged-pipeline.md) and [0035](0035-durable-queue-operations.md), and the Alertmanager rate-refusal status in [0029](0029-source-credentials-and-admission-limits.md). All other decisions in those records remain in force.

## Context

Alertmanager 0.35.1 treated Correlia's `429` as final for the current webhook notification. In the Docker check it made one request under each of inbox count, inbox age and per-source rate pressure. When the alert resolved before the next group flush, Correlia never received the firing state.

## Decision

On 2026-12-13, the owner chose `503` with `Retry-After` for shared inbox pressure on every webhook route and for rate refusals on Alertmanager sources only. Other source kinds keep `429` for source-rate refusals. Storage and blocking-output pressure already return `503`. Permanent request errors keep their status, and authentication and quota checks stay in the same order.

A refusal leaves no new inbox row or transport receipt. Admission limits and committed receipt handling do not change. Protected queue status keeps the current pressure reason. Ingress logs distinguish the refusal reason and include separate process-local counts for inbox and storage refusals.

## Consequences

Alertmanager can retry within the current notification flush. Version 0.35.1 uses per-group jittered exponential backoff and ignores `Retry-After` for webhook retries. Raising that header does not slow those retries. Correlia does not schedule retries of unaccepted work or add fairness across senders. A burst of groups can keep competing for admission, and a refusal that outlasts the sender's retry window can still lose an alert.

The shipped Icinga 2 sender treats both statuses as failures and does not retry. Generic clients should handle both statuses with backoff.
