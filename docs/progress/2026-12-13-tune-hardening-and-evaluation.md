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

## P3

J1, J2, A1 and A2 use the same scores for plain callbacks and replay. Six tests cover the refund policy, the ticket cases, redaction, invalid replies and call limits. D3 rejects negative, fractional, null and string maxima.

J3 ran against an isolated archive of Jidoka 1b0825bf with its test database and mocked inference. A temporary host test bound a synthetic lookup action to the existing fixture slot. It checked the active definition version, recovered the identical Turn without a second execution and rejected a different Agent. It saved [four synthetic rows](../../examples/04_eval/04_07_agent_evidence/fixtures) for a guess, success, failure and retry. Both revisions returned “open”. The guess earned 0.75 for attempts and 0 for completion. A failed lookup earned 1 for attempts and 0 for completion. Success and retry earned 1 for both.

The unmodified host session and Turn history suites passed 32 tests with the original fixture configuration, including unknown outcome recovery, split entries, room scope and denied reads. This verifies the desktop test host only. No production storage, server database or real tools were used.

## P4

P3 passed 362 tests on both seeds and 50 examples. R1 through R9 passed 374 tests on both seeds, 50 examples and the quality checks. The [score reference](../../guides/score_reference.md) records formulas, deviations and limits. Embedding requests use their own options. The first scripted embedding test caught an unsupported chat retry option. After removing that option from the test transport, the known-vector fixtures passed. No live requests were made.

## P5

T1 through T3 cover deterministic checks, policy verdicts and named JSON or JSONL cases. T4 through T6 exercise trial identity, pass rules, incomplete evidence, execution errors, comparison in either direction, missing pairs and case-level intervals. Both seeds passed 392 tests, including all 50 examples. Quality passed.

The first library-only unit run measured 88.97%. After adding tests for rejected options, bad sources, interrupted comparisons, invalid callbacks and teacher fallback, 280 tests covered 4,738 of 5,194 executable library lines (91.22%). Run `mix test test/tune --cover --seed 42` to check the 90% threshold. Mix excludes only test helper and example namespaces. The optional workbench and Mix tasks remain in the denominator.
