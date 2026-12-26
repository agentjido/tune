# 04 Evaluation

Evaluate saved and live application results, account for failures, and make a release decision.

## Lessons

- [04_01 Replay saved JSONL answers](04_01_saved_replay/README.md). Stream saved answers into `Tune.replay/1` and score them offline.
- [04_02 Score grounding and context precision](04_02_retrieval/README.md). Use independent judges for claim support and relevance in retrieval order.
- [04_03 Evaluate streamed CSV](04_03_streamed_csv/README.md). Keep parsing in the application and report exact match, abstention, and minimized cost.
- [04_04 Evaluate multi-turn support transcripts](04_04_support_transcripts/README.md). Use ordered transcript turns for separate escalation and resolution scores.
- [04_05 Supervise evaluation in the background](04_05_background_evaluation/README.md). Start evaluation under a host Task.Supervisor and publish application progress and reports.
- [04_06 Gate a release on paired evidence](04_06_paired_release/README.md). Require all score pairs, a correct critical route and a higher mean.
- [04_07 Check agent evidence](04_07_agent_evidence/README.md). Check each ticket and compare two tool budgets on the same trials.
- [04_08 Bind release evidence to the candidate commit](04_08_release_evidence/README.md). Hold a release when the independent check is missing, failed or from an older commit.

## Run with Plumbline

Tune selects a candidate on validation data. The host can use Plumbline to
check the test results before it accepts the candidate. The examples return
the assessment alongside the decision. The policy never changes the winner.

With Elixir 1.20, Mix installs the pinned Plumbline candidate.
Run these commands from the Tune root after `mix deps.get`.

```sh
mix test.examples test/examples/04_eval --warnings-as-errors
MIX_ENV=test mix run examples/04_eval/04_06_paired_release/demo.exs
MIX_ENV=test mix run examples/04_eval/04_07_agent_evidence/demo.exs
```

To use a trusted local checkout, first run
`export TUNE_PLUMBLINE_PATH=../plumbline`. Mix uses a separate build directory.
The [shared checks](support/paired_evidence.ex) stop the run if the requested
checkout lacks the assessment API. Elixir 1.18 uses plain Elixir rules and returns
`assessment: nil`. Both demos identify the active rule. Plumbline is a
development and test dependency only. The examples run offline.
