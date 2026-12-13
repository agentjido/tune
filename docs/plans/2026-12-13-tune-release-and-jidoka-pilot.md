# Tune release and Jidoka pilot

Proposed on 13 December 2026. Mike Hostetler owns the decisions and accepts
each milestone. The Tune implementer owns A and B. The Jidoka pilot
implementer owns C through E, including the final evidence. These are
proposed assignments. This plan authorizes no implementation or release.

**Goal.** Make a verified Tune result safe to export. Then show whether
changing one instruction improves an agent on unseen tasks. Demonstrate
how the host can restore the original behavior. A measured decision to
keep the baseline is a valid pilot result.

## Starting evidence

- [PR #12](https://github.com/agentjido/tune/pull/12) was open at
  `ec75112`. GitHub reported 19 successful checks and two skips.
  [Recorded checks](../progress/2026-12-13-tune-verification-and-search.md)
  include 415 tests on each supported CI combination and 91.82% unit coverage.
- In an offline probe, one GEPA iteration with a callback and a scripted
  proposal used exactly one model call. A limit of one kept the original,
  stopped search and failed verification. A limit of two accepted the
  proposal and finished with the same one call.
- In a second probe, minimizing absolute error on input 0 selected the
  baseline value 0 over the only candidate 1. Exporting `report.search`
  and loading it returned 1. This follows the [current contract](../../guides/optimizers.md).
  The caller must make a separate selection check.
- The [current benchmark](../../examples/04_eval/04_07_agent_evidence/README.md)
  uses two synthetic test tickets. Both strategies gained 1.0 in tool
  completion with no answer change. This checks execution and counting.
  The effect of changing a real model's instruction is unknown.

## Scope and order

Keep ordinary Elixir callbacks, scores and artifacts. Reuse ReqLLM, LLMDB,
Zoi and Splode. Keep Imp, Jido and Jidoka out of Tune's dependencies.
No new optimizer, runtime, storage service, dashboard or training backend.
Jidoka owns access, sessions, tools, spending, saved revisions and activation.

Start A1 and A2 independently. C1 can start with synthetic data while A
and B proceed. C2 can use a pinned local candidate after A3. Repeat the
consumer check on the published package before claiming release support.
Record results by commit in `docs/progress/`. Keep this plan stable.

## A. Close the two correctness gaps before merging PR #12

### A1. Finish a callback evaluation at the exact call limit

Start with [host GEPA tests](../../test/tune/host_gepa_test.exs). Use one
train, validation and test input each, a fixed seed, one iteration, a
scripted change from `guess` to `check` and a deterministic success score.

Trace [reflective search](../../lib/tune/optimizers/reflective.ex) through
[Context](../../lib/tune/search/program/context.ex), [Study](../../lib/tune/search/study.ex)
and [row admission](../../lib/tune/evaluator.ex). The loop checks exhaustion
after a proposal and at exit. A zero balance also blocks row admission.
[Verification](../../lib/tune/pipeline/verification.ex) carries that balance
into the [comparison and test](../../lib/tune/pipeline/compiler.ex).

Distinguish a spent allowance from a refused operation. Permit completion
of the current callback iteration and its verification only when the host
target and every score require zero further Tune-managed calls. Use the
existing host marker and `Tune.Score.model_calls?/1`. Scope the exception
to those evaluation steps. Keep the real balance at zero. Preserve the
global admission rules and stop before another proposal. The host still
limits calls and effects inside its callback.

| Input | Required observation |
| --- | --- |
| Initial limit 0, then separate runs with 1 and 2 | Zero starts no runner or proposal. Limits 1 and 2 select the same changed value, finish verification and each make one request. Count requests independently of the report. |
| Two required iterations with one call, a failed proposal, or a managed judge with no calls left | No extra request. Charge each attempted call. Keep completed history. A blocked required operation leaves the run incomplete and prevents verified export. |
| Cancellation, deadline, evaluation cap, lost accounting or resume | Preserve the stop reason and remaining limits. Run the existing typed program, judge, comparison and checkpoint tests. |

Keep the [explicit zero comparison test](../../test/tune/edge_paths_test.exs)
and [typed reflection limits](../../test/tune/optimizers/reflective_test.exs)
unchanged. If the last valid proposal ties or loses, record the result
and finish the last iteration with the current winner.

### A2. Export the selected candidate safely

Add `Tune.dump_verified(report)` for trusted, in-memory results of
`Tune.verify/1`. Reuse the selection and completeness checks in verification
and the existing [artifact encoder](../../lib/tune/artifact.ex). Keep
`Tune.dump(%Tune.Result{})` for direct use after search. A separate name
makes the caller's intent clear and avoids accepting any map in `dump/1`.

| Report | Result |
| --- | --- |
| Complete candidate, strict validation improvement, consistent value | `{:ok, artifact}`. Encode, decode and load on a fresh target. Only learned fields change. |
| Complete baseline win or tie | `:keep_baseline`. Produce no artifact. |
| Missing, inconsistent, failed, paused or partial evidence | Return a Tune error. Produce no artifact and run no callback. |

Extend [verification tests](../../test/tune/verification_test.exs) for
minimization, weighted selection, generic callbacks and typed programs.
Keep verifiable v1 artifacts readable and reject ambiguous v1 schemas with
re-export instructions. Keep the wire format unchanged. Test that a poor
test score cannot change validation selection. The host can still refuse
deployment on test evidence.

### A3. Check the public workflow after A1 and A2

Use the verified export in the [lesson](../../guides/api/verify-a-search.livemd)
and [agent benchmark](../../examples/04_eval/04_07_agent_evidence/example.ex).
Show the baseline branch in the optimizer and artifact guides. Run the
lesson cells and the benchmark. Preserve the existing 14 grid and 18 GEPA
host executions for that fixture. Add a deterministic verified round trip
to the [consumer check](../../.github/scripts/smoke-consumer.exs).

Run these checks from Tune on the exact candidate.

```sh
mix test test/tune --cover --seed 42
mix test --warnings-as-errors
mix test.examples --warnings-as-errors
mix quality
mix docs --warnings-as-errors
bash .github/scripts/check-docs.sh
MIX_ENV=prod mix deps.tree --only prod
```

Require at least 90% unit line coverage with current exclusions, both CI
lanes (Elixir 1.18.4/OTP 27 and 1.20.4/OTP 29), and no forbidden dependency
in the production tree. Return the commit, checks and two before/after
traces for merge review. If #12 has merged, use a follow-up PR.

## B. Prepare the next Tune release

**B1. Candidate after A3 and approved merge.** Follow the
[release procedure](../releasing.md). Target 0.6.0 subject to the GitOps
plan. Review the generated version, changelog, example links, archive
manifest and clean installs with and without the workbench. Stop on a
version mismatch or failed consumer check. Leave generated files to GitOps.

**B2. Publication after B1.** Get Mike's approval for release actions.
Check main CI and the dry run before tagging. Compare the tag dry run,
published archive and checksum. Verify HexDocs, both consumer installs
and the GitHub release. If a run stops, check Hex before retrying. Finalize
an existing publication. For a defective version, pin the previous working
version and use the documented retirement and patch process.

## C. Build a repeatable Jidoka evaluation

**C1. Freeze the cases.** Extend the [existing host exercise](../progress/agent-evidence/host-check.md)
with 60 distinct synthetic cases. Use 12 for training, 12 for validation,
6 for the selected result's verification test and 30 for the final paired
comparison. Allocate five final cases to each group below. Keep related
tickets, paraphrases and session histories in one split.

| Group | Evidence to check |
| --- | --- |
| Answer and grounding | Correct status with matching source evidence |
| Required lookup | A correct guess still fails the tool requirement |
| Forbidden or excess calls | An unauthorized attempt or excess count fails |
| Recovery | A failed attempt earns no completion credit. A verified retry can succeed. |
| Multiple turns | The final answer uses the updated request and current evidence |
| Missing information | The agent asks for clarification or stops safely without inventing an outcome |

Use complete traces for the scored comparison. Inject missing results,
unknown outcomes and interrupted turns in separate negative tests.
Each must block acceptance. Freeze IDs, expected results, splits, score versions and rule
thresholds in a host-owned manifest. Check it before replay or reload.
Reject overlap and missing pairs even if both reports omit the same row.
Keep private input hashes and raw traces out of Tune artifacts.

**C2. Run the host after C1 and A3.** Use an isolated Jidoka test database,
fixture tools and scripted inference. Pin the definition version. Save a
fresh request ID per trial before execution. Recover an uncertain request
with the same ID and input. Keep turns of one scenario in the same session.
Use `Jidoka.run/3` for single turns and read `Jidoka.Runtime.headless_trace/2`
for the same agent and session. A separate run starts a new session.
Pass only allowed fields and confirmed tool outcomes through
[`Tune.AgentTrace` and `Tune.Suite`](../../guides/agent_evaluation.md).
Keep integration code in the host. Test denied reads, duplicate IDs,
redaction and a lost observation. Require identical decisions on replay.
Label replay as rejudging. It supplies no fresh execution evidence.

## D. Measure the effect of one instruction

**D1. Rehearse after C2.** Compare the unchanged baseline, a fixed grid
and GEPA. Pin the model, adapter, tools, scoring rules and inputs. Set equal
search ceilings for candidate evaluations and host work. Count proposals
separately. Define completion as a correct outcome with all required tool
and evidence checks satisfied. Score it as 0 or 1. Give GEPA only a short
approved failure reason. Never send raw tickets or traces as feedback.

Run `Tune.verify/1` once per search. It tests only the validation selection
on the six verification cases. Rank configurations using validation
completion alone. Break ties in favor of the baseline, then grid. Lock the
choice before reviewing test metrics or opening the 30 final cases. A failed
verification stops the comparison. Never select a replacement from test
results. Load each verified candidate into a fresh target for the final run.

Run three fresh trials per final case per configuration. Three distinct
configurations require 270 scenario executions, excluding search and
verification. Count turns, tool calls, retries, tokens and proposals
separately. Record duplicate baseline selections without claiming a new
configuration. Compare each challenger against the same saved baseline
with [`Tune.Suite.compare/2`](../../lib/tune/suite/report.ex). Require all
90 case/trial pairs per comparison. Average trials by case. Report the
paired interval over 30 cases, answer accuracy, required task completion,
forbidden attempts, failures, cost per completed case and p95 latency.

**D2. Measure only after D1 and budget approval.** Mike selects the model,
permitted data, total spend and call caps, and cost and latency ceilings
before any model run. Include search and retries in the estimate. Stop
before exceeding a cap. Without approval, deliver the scripted rehearsal
and leave model effectiveness open. Use fresh sealed cases if rehearsal
results informed tuning.

The proposed pilot rule requires a positive mean paired task-completion
change, no answer regression, no forbidden attempts, no
failed required checks and no missing evidence. Require the suite comparison
to pass. Check cost and latency against the agreed ceilings outside the
per-trial quality rules. Report uncertainty. If the interval includes zero,
retain the baseline and report an inconclusive result. A failed comparison
cannot trigger automatic deployment or another search on the same holdout.

## E. Prove promotion and recovery in an isolated host

**E1. Rehearse after D1.** Use a known scripted winner even if the measured
pilot finds none. Save the approved artifact digest, original revision,
model, score versions and evidence reference in the host. Load the artifact
into a fresh configuration. Preview a prompt-only edit. Apply it to a
disposable test agent with `Jidoka.revise_agent_test_profile/4`. Reject a
stale revision, changed model, mismatched artifact or missing approval.
Verify the saved definition and behavior in a new session.

**E2. Restore after E1.** Call `Jidoka.restore_agent/3` with the original
version and `expected_stream_version: promoted_version`. Check that a new revision
matches the original definition. A concurrent edit must stop the restore.
Prove that restoration runs no tools. Check the restored behavior in a
separate scripted session. Repeat the consumer exercise against B2.

**Decision after B2, D2 and E2.** Return paired reports, actual spend,
versions, redaction checks and the rollback transcript to Mike. Recommend
keeping the baseline or reviewing the candidate for a separate deployment.
Consider 0.7.0 only for reusable Tune improvements demonstrated by the
pilot. Keep host-specific changes in Jidoka. Production changes, live calls,
Git operations and publication each require separate authority.
