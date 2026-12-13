# Tune hardening and evaluation, 2026-12-13

See the [plan](../plans/2026-12-13-tune-hardening-and-evaluation.md). All model checks use scripted replies. No publication or promotion is part of these checks.

## P1 and P2

- P0a and P0b. Charge interrupted judges conservatively. Exclude interrupted evaluations from selection. The baseline had 328 passing tests.
- H1, H2 and M11. Reject invalid optimizer scores, enforce demonstration limits and release workers on cancellation.
- M1 through M6. Stop empty searches and retain partial population counts.
- H3 and M8. Verify nested field types before loading. D2 confirmed. Keep verifiable v1 artifacts. Reject ambiguous types and re-export from trusted originals as described in the [artifact guide](../../guides/artifacts.md).
- M7 and H4 through H6. Preserve union types, validate nested output and scope KNN demonstrations.
- M9, M10 and M12. Validate roles and text. Keep score provenance.
- UI1. Show the stop reason for partial runs and allow comparison of available winners. Failed runs remain ineligible.
- DEP1. The Mix declarations and resolved tree contain neither Jido nor Jidoka. The core and workbench consumer checks passed. The workbench check needed the package registry to fill its cache.

On Elixir 1.20.5 and OTP 29, both seeds (42 and 17) passed 356 tests. All 50 example tests passed. Format, compilation with warnings as errors, Credo, Dialyzer, documentation build and link checks passed.

D3 confirmed. Preserve the four checks for valid policies and report an input error for an invalid maximum.
