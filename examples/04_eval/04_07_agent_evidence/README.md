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

## Limits

All tickets are synthetic. Each scripted tool costs one unit. There are
no network calls or live agents. The host owns production costs, permissions,
effects and any release action.

## Core Fit and Gaps

Tune evaluates plain maps and keeps trial scores. The host checks the saved
revision and authorizes export. The host can restore the original policy
without rerunning a tool. See the [integration guide](../../../guides/agent_evaluation.md).
