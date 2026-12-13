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

## Limits

All tickets are synthetic. Each scripted tool costs one unit. There are
no network calls or live agents. The host owns production costs, permissions,
effects and any release action.

## Core Fit and Gaps

Tune evaluates plain maps and keeps trial scores. The host checks the saved
revision and authorizes export. The host can restore the original policy
without rerunning a tool. See the [integration guide](../../../guides/agent_evaluation.md).
