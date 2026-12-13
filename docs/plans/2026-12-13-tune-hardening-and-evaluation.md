---
title: Tune hardening and evaluation plan
id: TUNE-EVAL-2026-12
status: proposed
date: 2026-12-13
---

# Tune hardening and evaluation plan

**Goal.** A Jidoka developer can compare two saved Agent revisions on the same
cases, explain a regression, and test a correction on fresh cases. An Elixir
application can use the same scores with plain data. Tune must work without
Jido or Jidoka installed.

**Owner and acceptor.** Mike Hostetler. This proposal covers the next six
phases. Review the evidence at the end of each phase. It sets no release date or
version. Implementation, external actions, provider use and publication need
separate authority. Keep this plan stable during execution. Record evidence
by task ID in [progress notes](../progress/).

| Phase | Requires | Result for review |
| --- | --- | --- |
| P1 | Start | Judge costs and search decisions remain correct under failure. |
| P2 | P1 | All other review findings have regression tests. Core and workbench users can run Tune without Jido or Jidoka. |
| P3 | P2 | A Jidoka host can supply evidence for both archived agent metrics. |
| P4 | P3 | Retrieval, answer and agent scores cover the selected Ragas workflows. |
| P5 | P4 | An ExUnit suite can repeat cases, apply policies and explain failures in CI. |
| P6 | P5 | One offline exercise proves the full path from a saved regression to a held-out check. |

Start with **P0a and P0b** under a future implementation order. They can use
separate failing tests. Review their fixes together because both affect the
same evaluator. Complete each checkpoint before the next group. Tasks in a
group can start together unless a dependency is stated. Assign one Tune
maintainer per task. A Jidoka maintainer owns host check J3.
Split large tasks by scorer or caller before assignment.

The [existing roadmap](roadmap.md) records wider ideas. This plan sets the
order for evaluation work. The [dependency rule](#dependency-and-compatibility-decisions)
applies to every phase. Review D2 before changing artifact fingerprints in H3.
Review D3 before porting the agent scores in A1 and A2.

## Starting point and constraints

At Tune `7a25d3a` (0.5.1), [replay](../../lib/tune/replay.ex) accepts saved
rows. [Host runners](../../guides/host_integration.md) execute application code.
Both use [named scores](../../lib/tune/score.ex) and
[evaluations](../../lib/tune/evaluation.ex). [Compare](../../lib/tune.ex)
runs a baseline and a search result or artifact on a selected split.
[Two recorded evaluations](../jido-agent-eval.md) currently need a host join.

An earlier offline review ran 328 tests at each of seeds 42 and 17 against
freshly compiled sources. Both runs passed. Separate probes exposed the
failures below. Those runs provide a baseline. Each fix still needs a
reproducible test that fails before the fix and passes after it.

- Keep one case, evaluation and [comparison](../../lib/tune/comparison.ex)
  path. Add scores through `Tune.Score`. A parallel agent engine would duplicate
  the budget, coverage and comparison rules.
- **Tune must never depend on Jido or Jidoka.** This rule covers direct,
  transitive, optional, development and test dependencies. Keep all code
  that calls either framework in the host application.
- Keep the [current dependencies](../../mix.exs). Use Zoi for data contracts,
  Splode for errors, ReqLLM for model requests and retries, and LLMDB for
  model metadata. Keep Phoenix Playground and Plug optional. Assess other
  libraries on their merits. There is no limit on the number of dependencies.
- Keep replay separate from execution. Replay can call an explicitly configured
  judge. It must never run a target, tool or Agent. Keep target model and
  adapter fixed in program search. Set teacher and proposal models explicitly.

## P1. Protect budgets and winner selection

Use [scripted requests](../../examples/support/transport.ex). Count each
Tune-managed attempt, including failed attempts. Keep HTTP retries inside
ReqLLM. Check the request log against the recorded counts, per role.

| Task | Change and acceptance test |
| --- | --- |
| P0a | Validate every [faithfulness](../../lib/tune/scores/faithfulness.ex) context before extraction. Four rows with a map in the context list sent four requests under a cap of two and recorded zero. Expect zero dispatches for invalid input. Force a failure after one valid dispatch and retain its charge. Stop on lost accounting. |
| P0b | Separate a global shortage from a row cap in the [evaluator](../../lib/tune/evaluator.ex). Use two candidates, two context judgments each, no row cap and `failure_score: 0`. Global caps 1, 2, 3 and 4 must yield no winner, one eligible candidate, one eligible candidate and two eligible candidates respectively. Only the cap of 4 completes the search. Preserve explicit penalties for ordinary failures. |

**Check 1.** Repeat serially and concurrently. No cap is exceeded. A global
interruption cannot become a scored failure. A valid earlier winner survives.

| Task | Change and acceptance test |
| --- | --- |
| H1 | Keep failure status through [SIMBA](../../lib/tune/optimizers/simba.ex) training. A failed score with fallback zero cannot become a positive example ahead of a valid cost of 10. Check named, weighted and minimized scores in SIMBA, MIPROv2, Optuna and reflective selection. |
| H2 | Honor zero labeled and bootstrap caps in [example selection](../../lib/tune/optimizers/example_sets.ex). With one random candidate, expect zero teacher calls and zero demos. Check the shared Optuna and MIPROv2 paths and a positive cap. |
| M11 | Protect supervisor cleanup from the first allocation in the evaluator. Raise on the second cancellation check. After three runs, verify that all three supervisors exit. Keep the original failure visible. |

**Check 2.** Compare the winning examples, scores, charges and process exit
signals with the test expectations. A completed evaluation means that Tune
attempted the selected cases. Report eligibility and score coverage separately.

## P2. Harden the remaining contracts

### Search limits and numeric results

| Task | Change and acceptance test |
| --- | --- |
| M1 | Reject an empty GEPA predictor selection, including a program with no predictors, before the baseline. Expect a typed error and zero calls. |
| M2 | Stop [program search](../../lib/tune/search/program.ex) at `cases: 0` before opening a required split or making a proposal. Cover GEPA, SIMBA, COPRO, MIPROv2 and InferRules. |
| M3 | Stabilize SIMBA softmax by subtracting the maximum before exponentiation. Test a score of 1 at temperature 0.001, 200 at 0.2 and equal scores. |

**Check 3.** Empty runs do no work. Valid runs return finite weights and
reproducible choices with the same seed.

| Task | Change and acceptance test |
| --- | --- |
| M4 | Reject empty [integer ranges](../../lib/tune/space/integer.ex) such as `10..1//1` and `1..10//-1`. Preserve valid descending ranges. |
| M5 | Stop [genetic search](../../lib/tune/search/genetic.ex) with `:evaluation_limit` and `complete?: false` when only 5 of 100 initial candidates run with zero generations. Keep the best valid result. Check the full population too. |
| M6 | Compare the means of `[0.0, 0.3, 0.9]` and its rotations consistently. Expect a tie in both directions. Verify a real small difference and reversed minimize and maximize decisions. |

**Check 4.** Inspect the reported stop reason, best candidate and paired
deltas. Preserve real changes when correcting floating-point error.

### Typed data and execution

| Task | Change and acceptance test |
| --- | --- |
| M8 | Reject transformations on nested map keys in [field validation](../../lib/tune/field.ex). Trimming must never merge `" x "` and `"x"`. |
| H3 | After M8 and D2, fingerprint the complete recursive type in [program artifacts](../../lib/tune/artifact/program.ex). Reject changed map value types even with empty demos. Distinguish float from number. Accept a prose-only change. Check before replacing parameters. |

**Check 5.** Load trusted old fixtures and new round trips. Prove that a
rejected artifact leaves the target intact. Verify the rollback reader.

| Task | Change and acceptance test |
| --- | --- |
| H4 | In [XML](../../lib/tune/adapter/xml.ex), parse `<res>4</res>` as the integer 4 in an array or integer union. Reject malformed nonempty arrays. Preserve valid empty arrays. |
| M7 | Round-trip `"10"`, `10` and `"hello"` in mixed string and integer unions through Chat and XML. Preserve the value and its type. |

**Check 6.** Run the same typed fixtures through the supported adapters.
Preserve existing plain string and nullable field behavior.

| Task | Change and acceptance test |
| --- | --- |
| H5 | Correct [KNN](../../lib/tune/knn.ex) scope resolution under a one-member ensemble. The generated bootstrap demo must reach the target prompt. Compare with a direct call and keep nested trace names. |
| H6 | Validate nested [program output](../../lib/tune/execution.ex) before a custom reducer sees it. Reject a string in an integer field and retain the calls and errors. |

**Check 7.** Verify equivalent direct and nested behavior on valid and
invalid inputs. Check prompt contents as well as final answers.

### Saved evidence and reporting

| Task | Change and acceptance test |
| --- | --- |
| M9 | Export the selected named mean and coverage in [artifacts](../../lib/tune/artifact.ex). Preserve weighted components without inventing a raw mean. Read genetic settings from the actual metadata. |
| M10 | Reject invalid UTF-8 keys and values such as `<<255>>` during [generic export](../../lib/tune/artifact/generic.ex). Every successful dump must encode as JSON. |
| M12 | Reject unsupported call roles and ambiguous `:judge` and `"judge"` keys before conversion. A tuple must return a controlled error. Preserve correct totals on a round trip. |

**Check 8.** Compare the decoded export with the in-memory result. Check
that errors reveal no secrets.

| Task | Change and acceptance test |
| --- | --- |
| UI1 | Show partial results in the [workbench](../../lib/tune/ui/runner.ex) when the worker finishes but the search stops early. Show the reason in list, detail and comparison views. Keep partial evidence available for inspection. |
| DEP1 | Check Tune's dependency declarations and resolved dependency trees for Jido and Jidoka. Run the existing [consumer checks](../../.github/scripts/smoke-consumer.sh) in both core and workbench modes without either framework. Repeat after dependency changes. |

**Check 9.** Review all 20 findings and UI1 against passing tests. Run the
offline checks below. Do not start the agent port with an open budget,
selection, type or export regression.

## P3. Integrate with Jidoka and port the two agent scores

**First useful result.** A developer exports two redacted JSONL files from
Jidoka and runs the same Tune study on each. The report explains why one
revision failed even though both gave the correct answer.

| Ticket T-1 fixture | Answer | Archived tool score with one required lookup | Successful lookup |
| --- | --- | --- | --- |
| Agent guessed the correct status | Pass | 0.75 | Fail |
| Lookup returned an error | Pass | 1.00 | Fail |
| Lookup succeeded | Pass | 1.00 | Pass |
| Trace was unavailable | Pass | Unavailable | Unavailable |

This example assumes both the answer and tool status are checked.
A missing trace blocks the decision even when the answer is correct.

**Design.** Jidoka can call Tune. Tune never calls Jidoka or Jido.
Jidoka owns the conversion from a saved Turn to a plain Tune row. Use the
same conversion for a function runner and for exported JSONL. Tune owns
the row format and the scores. Any Elixir application can supply these rows.
The host keeps credentials, access checks, tools and side effects.

At Jidoka `1b0825bf`, `Jidoka.run/3` returns a saved outcome with
`session_id`, `turn_id`, `status` and `output`. The result alone cannot prove
a tool ran. In Jidoka, `Jidoka.Runtime.headless_trace/2` checks the Agent and
returns ordered trace metadata. See `lib/jidoka.ex`, `lib/jidoka/runtime.ex`,
`lib/jidoka/runtime/session_store.ex` and `test/jidoka/runtime_session_test.exs`.
Treat these as host source references. Tune never calls them.

### Proposed agent row, version 1

Keep the [existing replay envelope](../../lib/tune/replay.ex). Apply these
requirements only when an agent score needs them. Use string keys on disk.

| Field | Who supplies it | Rule |
| --- | --- | --- |
| `id` | Test author | Stable case ID across revisions. Pair the same trial number across revisions. Keep each execution ID separate. |
| `input` | Test author | Task, user input and permitted context. Give the target only its inputs. |
| `expected` | Test author | Expected outcome, tool rules, reference answer and rubric as needed. Keep these out of the target prompt. |
| `output` | Host | Response, outcome status and ordered tool calls. Include transcript, errors and retrieved contexts only when available and allowed. |
| `metadata` | Host | Format version, Agent ID, observed definition version, Session ID, Turn ID, trial number, execution ID and evidence completeness. Store host usage separately from Tune judge costs. |

Map the headless outcome's `output` to `output.response`. Convert
`tool_attempts` from the [older example](../jido-agent-eval.md) to
`output.tool_calls`. Keep one list inside Tune. For each attempt retain the
sequence, name, call ID, round, status and duration when available.
Use `ai_tool_attempt` entries for the selected Turn.
Preserve repeated calls. Never count both a tool event and its recorded result.
Arguments and result excerpts need explicit permission and a source. The
trace metadata alone does not establish them. A verified empty list means
zero calls. Missing, truncated or denied evidence makes the affected score
unavailable. A required score with missing evidence blocks acceptance.

| Task | Change and acceptance test |
| --- | --- |
| J1 | Specify the row with synthetic fixtures for success, no call, failed call, retry and incomplete evidence. Validate the required fields once per boundary. Reject conflicting key forms. Keep external IDs as strings. |
| J2 | After J1, run the same plain maps through `Tune.replay/2` and an offline `Tune.new/2` runner without Jido or Jidoka installed. Require identical named scores and zero target executions on replay. |

**Check 10.** Pass a JSONL round trip. Put a unique secret marker in a
discarded field. Check that it never appears in a judge request, score
detail, report or artifact. Use an allowlist and size limits before export.

### Port from the archive

The current `jido_eval` checkout at `fe0c9b9` lists Faithfulness and Context
Precision. The two agent metrics are in `_ArchivedJido/jido_eval` at `fd931ba`
on `feature/agent-trace-evaluation`. Use `lib/jido_eval/metrics/agent/`,
`lib/jido_eval/agent_trace.ex`, `test/fixtures/agent_trace_samples.jsonl` and
the metric and integration tests as the behavioral reference. Translate
legacy span names and `final_response` in a migration example. Leave the
archive and its registry, configuration and runner outside Tune.

| Task | Change and acceptance test |
| --- | --- |
| A1 | Port `ToolUseCorrectness`. Count required occurrences, forbidden names, ordered subsequence and maximum call count. Each check has weight 1/4. Omitted checks pass for compatibility. Report each result. One missed requirement scores 0.75. Reject invalid rules and flag an empty policy before a suite can pass. |
| A2 | Port `TaskSuccess` through the [judge path](../../lib/tune/score/judge.ex). Bound the task, input, outcome, response, tool timeline, errors, counts and rubric. Require boolean success, a score in [0, 1], reasoning and optional failure modes. Test invalid replies, zero allowance and a failed request with usage. |
| J3 | After A1 and A2, verify the host conversion in an authorized Jidoka checkout. Run two scripted saved revisions with the same answer. Only one completes the required lookup. Compare exported rows offline. Test a wrong Agent, a failed lookup, a retry and an unknown outcome. |

**Check 11.** The answer scores tie. The missing lookup fails its specific
rule. A failed lookup can satisfy name presence but must fail the separate
success check. A judge cannot override a required tool check. Compare with
the [existing tool example](../../guides/examples/score-tool-calls.livemd).
Run Tune's score tests with synthetic rows and scripted judge replies.
Run J3 in Jidoka's test suite. Jidoka can compare its exported rows with
the same fixtures. Mark host verification pending until J3 passes.

**Jidoka operating rules for J3**

- Use a fresh Turn ID for each independent trial and revision. Reuse the ID
  with the same input only to recover that trial. Hold unknown outcomes for
  recovery. Prevent duplicate side effects. Pin the test revision in the host
  or reject a run if the revision cannot be established.
- Start with headless runs. For Chat, use authorized `Jidoka.read_turn_history/3`
  or the granted `chat.turns.read` operation. Follow both sequence and text
  cursors. Test a split entry, another room and a denied read. Chat excerpts
  alone cannot prove argument values or execution status.
- Keep access checks, inference bindings, storage and redaction in Jidoka.
  Return case ID, trial number, metric, status, score, reason and a safe evidence
  reference to the host. The host can link a failure to its Turn. No Tune
  callback can edit a saved revision or open a Session implicitly.

## P4. Close the Ragas gaps for text and agent evaluation

Use the [Ragas metric catalog](https://docs.ragas.io/en/stable/concepts/metrics/available_metrics/)
as a comparison list. Pin a reference version and formula for each score.
Use small hand-calculated fixtures and scripted intermediate decisions. Record
differences in field requirements, defaults and empty inputs. Model outputs
can vary. A matching name alone does not establish equivalent behavior.

| Task | Change and acceptance test |
| --- | --- |
| R1 | Add explicit output contexts to [faithfulness](../../lib/tune/scores/faithfulness.ex) and [context precision](../../lib/tune/scores/context_precision.ex). Keep input contexts as the default. In output mode, missing evidence must fail without fallback. Swapping the only relevant document from rank 2 to rank 1 must change precision from 0.5 to 1.0. |
| R2 | Add ID-based precision and recall at k, reciprocal rank and normalized discounted cumulative gain. Specify duplicate IDs, ties and empty relevance sets. Verify ranks by hand without model calls. |
| R3 | After R1, add [context recall](https://docs.ragas.io/en/stable/concepts/metrics/available_metrics/context_recall/) and entity recall. Separate the share of supported reference claims from the share of recovered reference entities. Verify 2 of 3 claims and 1 of 2 entities independently. |

**Check 12.** Retain the [retrieval example](../../examples/04_eval/04_02_retrieval/example.ex)
with faithfulness 1, precision 7/12 and five scripted calls. Repeat the
rank swap on held-out data. Preserve the per-case call allowance.

| Task | Change and acceptance test |
| --- | --- |
| R4 | Add [factual correctness](https://docs.ragas.io/en/stable/concepts/metrics/available_metrics/factual_correctness/) using claim precision, recall and F1. Test a supported but incomplete answer and a complete answer with an extra false claim. |
| R5 | Separate [noise sensitivity](https://docs.ragas.io/en/stable/concepts/metrics/available_metrics/noise_sensitivity/) for relevant and irrelevant contexts. Minimize each. Add a distracting passage and check which false claim it supports. |
| R6 | Add semantic similarity and [response relevancy](https://docs.ragas.io/en/stable/concepts/metrics/available_metrics/answer_relevance/) using explicit embeddings and generated questions where required. Test known vectors, zero norms, dimension errors and budget exhaustion. Label a rubric-only relevance score separately. |

**Check 13.** Record the maximum generated questions, claims and context
checks per case. Check the call count at the limit and one below it. Require
`model_calls?/1` for model-backed score structs. Preserve partial evidence
on timeout. Report embedding calls separately.

| Task | Change and acceptance test |
| --- | --- |
| R7 | Add [tool call accuracy and F1](https://docs.ragas.io/en/stable/concepts/metrics/available_metrics/agents/). Specify ordered and unordered matching, argument comparison and one-to-one duplicate matching. A missing argument cannot pass an argument check. Keep A1 unchanged. |
| R8 | Add goal accuracy with and without a reference, plus topic adherence over ordered turns. Test a successful final answer after a topic violation. Keep goal, topic and action evidence separate. |
| R9 | Add shared and per-case rubrics with explicit score ranges and precedence. Validate missing criteria before dispatch. Reuse the same structured verdict path for P5. |

**Check 14.** Prepare a comparison table of each selected metric, its
reference version, fixture, expected result and known deviations. Keep
multimodal, SQL, vendor-specific scores, synthetic dataset generation and
human calibration outside this first scope.

## P5. Close the Tribunal gaps for ExUnit and CI

Use the [Tribunal 3.1.0 assertion and dataset guide](https://hexdocs.pm/tribunal/readme.html)
as the workflow reference. Let ordinary Elixir functions return results for
ExUnit to assert. Keep one scoring implementation for suites and search.

| Task | Change and acceptance test |
| --- | --- |
| T1 | Provide deterministic checks for equality, contains any/all/none, prefix, suffix, regex, grapheme and word counts, edit distance, JSON fields and latency. Test Unicode, missing fields and each threshold boundary with zero calls. |
| T2 | Reuse R4, R6 and R9 for correctness, relevance, similarity and policy checks. Cover refusal, personal data and toxicity with positive and negative fixtures. Keep verdict, threshold, reason and operational error distinct. |
| T3 | Load named cases from JSON and JSONL. Validate IDs and expected checks before execution. Show a failing row with its file and line or index. Allow host conversion from CSV and YAML. |

**Check 15.** Score a saved output and a callback result with the same
assertions. ExUnit must distinguish a failed quality check from a provider
error. Do not execute code or create atoms from dataset values.

| Task | Change and acceptance test |
| --- | --- |
| T4 | Repeat a runner with a fresh execution ID per trial. Support all, any, strict majority and minimum pass rate. Two of three passes a majority and fails all. A two-way tie fails majority. Rejudging one saved answer must be labeled separately. |
| T5 | Compare saved evaluations without rerunning either side. Join by stable case and trial keys. Reject duplicates, changed inputs or references and incompatible score, direction, rubric or judge versions. Mark missing pairs explicitly. Ignore row order. |
| T6 | After T4 and T5, return a per-case and per-group report with pass counts, missing pairs, errors, coverage, budgets and regressions. Fail CI for an unmet required rule, incomplete required evidence or a suite error. Test all three and a passing run. |

**Check 16.** A high overall mean cannot hide a critical failed case. Report
raw paired deltas and denominators. Aggregate trials within each case before
calculating a paired interval over cases. With too few pairs, show the counts
and omit the interval. Cap work by cases × trials × per-trial allowance.
Keep generated adversarial datasets, a macro language and hosted reporting
outside this scope.

## P6. Verify adoption and recovery

| Task | Change and acceptance test |
| --- | --- |
| V1 | Replay the two redacted J3 exports in a clean Tune application without Jido or Jidoka. Detect the missing lookup with equal answers. Reverse the revisions and verify the opposite direction. Delete a trace and require an incomplete result. Confirm zero Agent executions. |
| V2 | Run a scripted host function on disjoint training, validation and test cases. Select a configuration on validation. Use `Tune.compare/3` on untouched test cases. Require the tool rule, coverage and cost checks before recommending the winner. Repeat with an interrupted run. |
| V3 | After V1 and V2, supply a numbered offline example, paired example test, host conversion guide and score reference. Register new package guides in `guide_toc/0`. Verify a clean consumer, original score callbacks, old exports and rollback. |

**Final check.** After V3, give Mike the two redacted reports, compatibility
results and a list of remaining gaps. A host reviewer must be able to identify
the failing Turn without reading a raw trace. Tune must never promote a revision.

## Dependency and compatibility decisions

Mike set the order in D0 and the dependency rule in D1. D2 and D3 remain
open for his review at the points below.

| ID | Prerequisite and review point | Decision and evidence |
| --- | --- | --- |
| D0 | Request of 2026-12-13, fixed | Harden Tune first. Then port the two archived agent scores and address the selected Ragas and Tribunal gaps. |
| D1 | Clarification of 2026-12-13, fixed for all phases | Tune must remain independent of Jido and Jidoka. Other dependencies are permitted. Verify the rule in DEP1, J2 and V1. |
| D2 | P1, before H3 changes the artifact format | Which v1 contracts can be verified? Accept only provably compatible contracts. For ambiguous hashes require re-export from trusted originals. Approve the reader and recovery fixtures before changing the writer. |
| D3 | J2, before A1 and A2 | Which legacy behaviors must survive? Preserve valid four-check scores. The archive silently ignored an invalid maximum. Recommend an explicit input error and a migration note. Check archived fixtures and approved judge fields. |

## Checks and rollout for future implementation

- For each task, capture the failing case, passing control and corrected
  result. Put behavior tests in `test/tune/`, contract tests in
  `test/contracts/` and example tests in `test/examples/`. Keep default runs
  offline. Use synthetic data and scripted ReqLLM responses.
- At each phase boundary run `mix test --warnings-as-errors` with seeds 42
  and 17, `mix test.examples` and `mix quality`. Follow the
  [CI matrix](../../.github/workflows/ci.yml) for Elixir 1.18.4 / OTP 27
  and 1.20.4 / OTP 29. Run `mix docs` and `bash .github/scripts/check-docs.sh`
  for guide changes. Verify J3 in the host under its own test rules.
- Introduce optional scores and evidence fields before migrating examples.
  Keep existing defaults and [host callbacks](../../guides/host_integration.md)
  available. Keep raw transcripts, credentials and request options out of
  learned artifacts. Preserve the original artifact, reader and host revision
  so the host can revert without rerunning tools.
- Stop rollout on an unaccounted call, a false winner, an incompatible load,
  a leaked field or an unexplained score difference. Record the first failing
  fixture. Resume only after that fixture and the phase checks pass.
  Release work follows the [release procedure](../releasing.md) separately.
