---
name: tune-study
description: >-
  Design and verify a bounded Tune study that decides whether to keep the
  baseline, review a candidate or collect more evidence. Use when asked to
  tune, compare or verify a Tune configuration or prompt against labeled cases.
---

# Tune study

Turn one concrete question into a reproducible Tune experiment and an
explicit decision. Start offline with synthetic cases and no credentials.

Not for: "Why is replay slower on my laptop?" Run `.agents/benchmark`
instead. Timing is never evidence that a candidate is better.

## Pick the call

- `Tune.evaluate/2` scores one configuration on one split.
- `Tune.compare/3` is a fixed paired comparison of two known configurations
  on the same split. No search.
- `Tune.verify/1` searches on validation, rechecks the winner against a
  fresh baseline on validation, then runs only the selected value on test.

## Procedure

1. Write the plan before search: target, baseline, allowed changes
   (`Tune.vary/2`), metric and direction, failure handling, decision
   threshold and call budget (`Tune.limit(model_calls: n)`). Record the
   splits, seed if any, runner, and the Elixir, Tune and ReqLLM versions.
2. Use finite, independent validation and test cases, plus `train` when an
   optimizer needs it. Keep expected labels out of the runner. Tune rejects a
   repeated input or explicit ID across splits before the first candidate
   runs. A new ID or label does not make a repeated input independent.
3. Run `Tune.verify/1`. Report the validation delta and the selected test
   score separately, with split sizes, calls against budget, failures and
   class-level results. The baseline does not run on test, so never invent a
   paired test delta. Flag a test split too small for a release decision.
4. Decide:
   - Validation tie or loss: keep the baseline (`selected: :baseline`).
   - Incomplete or failed verification: stop and report. No artifact.
   - Validation win: Tune selected a candidate. Release needs the owner's
     separate threshold on independent test evidence. Too few test cases
     means collect more evidence.
5. Export only with `Tune.dump_verified/1` on the trusted report. It returns
   `:keep_baseline` on a tie or loss. Get approval before model calls,
   export or deployment. Report scripted, local-model and hosted results
   separately. Scripted ReqLLM replies count against the budget but are not
   external inference.

Details: [Verify a search](../../../guides/api/verify-a-search.livemd),
[Artifacts](../../../guides/artifacts.md),
[verification tests](../../../test/tune/verification_test.exs) and
[selection logic](../../../lib/tune/pipeline/verification.ex).

## Worked example

Prompt: "Should ticket routing send risk 60 and above to review instead of
50? Use the synthetic tickets, no models."

Study, from the verify guide: `route` returns `"review"` when
`risk >= threshold`. Validation is `a: 52 standard`, `b: 61 review`. Test is
`c: 55 standard`, `d: 64 review`. Vary `threshold: [50, 60, 70]`, score
`:accuracy` with `%Tune.Scores.Classification{}`, higher is better, grid
search, budget `model_calls: 0`.

| Check | Result | Decision |
| --- | --- | --- |
| Verify `[50, 60, 70]` | `selected: :candidate`, threshold 60, validation accuracy delta +0.5, test accuracy 1.0, `calls: %{}` | Tune selects 60 |
| Vary `[50, 40]` | Both score 0.5 on validation | Tie keeps baseline; `dump_verified` returns `:keep_baseline` |
| Test `e: 52 review` | `{:error, "reused input in test"}` before search | Replace with independent data |

Result:

```text
Question: threshold 60 vs 50 for review routing
Metric: accuracy, higher is better; ties keep baseline
Splits: validation 2, test 2, no train; runner: local function
Calls: 0 of 0 budget; scripted 0, local model 0, hosted 0
Validation: baseline 0.5, candidate 1.0, delta +0.5
Test (selected only): 1.0 on 2 cases; both classes correct; no paired delta
Tune selection: candidate threshold 60
Release decision: collect more evidence. 2 test cases cannot meet a
release threshold. Keep 50 in production; no artifact exported.
```

Budget check: the typed study in the verification tests uses scripted
replies. `Tune.limit(model_calls: 2)` fails and `model_calls: 3` succeeds
with `calls: %{target: 3}`. Those are scripted calls, with zero external
inference.

## Repository checks

Report the study decision separately from whether the repository passed.

```sh
.agents/verify --quick
mix test test/tune/verification_test.exs
mix test.examples
.agents/summarize
```
