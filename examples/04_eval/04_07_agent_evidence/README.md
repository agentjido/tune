# 04_07 Check agent evidence

Both ticket handlers answer “open”. Only the second handler completes the
required lookup. Compare the redacted [guess](fixtures/guess.jsonl) and
[verified](fixtures/verified.jsonl) exports. A [failure](fixtures/failed.jsonl)
earns attempt credit. A [retry](fixtures/retry.jsonl) can earn completion too.

Read [the workflow](example.ex), [the demo](demo.exs) and
[the paired tests](../../../test/examples/04_eval/04_07_agent_evidence/example_test.exs).

```sh
MIX_ENV=test mix run examples/04_eval/04_07_agent_evidence/demo.exs
mix test.examples test/examples/04_eval/04_07_agent_evidence --warnings-as-errors
```

The answer scores tie. Completion improves by 1.0. Reversing the revisions
shows a regression. Removing the trace blocks the decision.

The second exercise evaluates a baseline on training tickets, selects a
policy on validation tickets, reloads the artifact and compares it on new
test tickets. Expect a recommendation for a complete run and a hold on
interruption. Missing evidence or excessive tool cost also stops acceptance.

[Run with Plumbline](../README.md#run-with-plumbline) to inspect the
recommendation. The standard requires a complete search, paired evidence,
better lookup results and a correct answer and lookup on each ticket. The
cost limit applies to each ticket. For example, `AgentEvidence.run(max_cost: 0)`
returns a hold with gaps for `agent.test-1.cost` and `agent.test-2.cost`.

## Offline benchmark

The demo prints a JSON record for each strategy. Both start with a guess.
Grid tries two policies. GEPA gets one scripted instruction through ReqLLM.
Both verify on the same splits, reload the artifact and compare on two
independent tickets. Each has two validated candidates, an answer change of
zero and a completion change of +1. Grid uses 14 host calls and no proposals.
GEPA uses 18 host calls and one proposal. The extra four calls run the parent
and child on two training cases. The count includes verification and a
separate paired comparison for both strategies. Repeat only with safe inputs.
These fixed results check execution and accounting. They cannot predict
live model quality or cost.

## Three prompts on 30 held-out tickets

The last JSON line comes from the [pilot](support/pilot.ex). Read the
[ticket fixture](support/tickets.ex) first. It generates ten families of
six cases each. Families 1 and 2 train GEPA. Families 3 and 4 select a
prompt. Family 5 checks each selected result. Families 6 through 10 stay
out of both searches. The fixture scripts the answers, failed calls and
retries for each instruction.

Grid and GEPA each have a limit of 80 host runs, five search evaluations
and one managed model call. Grid uses 54 host runs. GEPA uses 78 and one
scripted proposal. The counts include validation and verification. Only
validation decides the preferred prompt. Reload each selected artifact
before starting three fresh trials on each of the final 30 tickets.

| Prompt | Passed trials | Tool attempts | Retries |
| --- | ---: | ---: | ---: |
| Original | 30/90 | 0 | 0 |
| Grid | 60/90 | 60 | 0 |
| GEPA | 90/90 | 75 | 15 |

The [pilot](support/pilot.ex) also checks a budget for the whole batch.
With Plumbline enabled, `Pilot.assess(pilot.gepa, 60)` reports 15 excess
attempts. A limit of 75 passes. Both assessments use the same measured
results. They make no new tool calls. These limits illustrate two possible
policies. They do not change the selected prompt.

Check the answer, source citation, required calls, forbidden calls, maximum
attempts and verified outcomes. A correct guess can fail. Each pair uses
the same case and trial number. The pilot checks the complete list even
when both sides omit the same trial. It also scores the saved traces again
and checks that the verdicts match. Replaying a trace adds no fresh trial.

The interval uses 30 case means. The cases share templates, so the numbers
describe this fixture only. Count one synthetic cost unit per logical turn
and tool attempt. The reported time measures the local callback. The pure
fixture simulates the final answer for a correction. The separate
[host exercise](../../../docs/progress/2026-12-13-tune-release-and-jidoka-pilot.md)
runs both turns in one Jidoka session and checks rollback.

## Limits

All tickets are synthetic. The demo uses no network calls or live agents.
The host owns production costs, permissions, effects and any release action.

## Core Fit and Gaps

Tune evaluates plain maps and keeps trial scores. The host checks the saved
revision and authorizes export. The host can restore the original policy
without rerunning a tool. See the [integration guide](../../../guides/agent_evaluation.md).
