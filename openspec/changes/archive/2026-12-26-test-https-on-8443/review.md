# Review

## Metadata

- **Round:** 2
- **Prior round:** 1 (APPROVE_WITH_CHANGES)
- **Reviewer:** cross-model CLI (omp, openai-codex/gpt-6.3-astra)
- **Reviewed:** Revised `design.md`, `network_probe.py`, `network_test.dart`, `https_access_test.dart`, `compose.https.yaml` and the supplied round 1 review and diff.

## Findings

### Critical (blocking)

None.

### Moderate

**M1 closed.** D3 now requires exactly one unrestricted TCP `443:443` mapping on `services.nginx`, without the test override. A UDP mapping, restricted host address, wrong service or missing publication fails the check. The running-stack assertions retain coverage of both loopback ports. No regression found.

**M2 closed.** D2 distinguishes an omitted phase from an explicit `closed` or `open` phase. `inspect` retains its existing port list. `remote` checks 8443 in both phases, exempting only host addresses while the site is open. Container addresses must still refuse both ports. No regression found.

### Suggestions

All three round 1 suggestions are addressed. The redundant binding collection and ordinary-network probe expansion are gone. The missing-settings row now matches the distinct failure paths. The hosted proof accounts for shallow checkout and requires `EADDRINUSE`. None of these corrections weakens the existing checks.

When implementing the temporary workflow, use the full commit SHA for the explicit fetch. The abbreviated `a3e81e36` identifies the revision in the design but is insufficient as a literal fetch refspec.

**What can we delete?** Nothing further. The existing Compose override remains the simplest standard solution. No additional machinery or out-of-scope behaviour remains in the revised decisions.

## Verdict

VERDICT: APPROVE

## Required Changes

None.

CHANGES_APPLIED: n/a

## Rebuttals

None.