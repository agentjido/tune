# 04_06 Gate a release on paired evidence

## What you will learn

Compare the same holdout cases in order and apply an application release rule.

## Read the code

Read [the workflow](example.ex), then [the demo](demo.exs) and [the tests](../../../test/examples/04_eval/04_06_paired_release/example_test.exs).

## Run it

```sh
MIX_ENV=test mix run examples/04_eval/04_06_paired_release/demo.exs
mix test.examples test/examples/04_eval/04_06_paired_release --warnings-as-errors
```

Mean routing accuracy improves from 1/3 to 2/3. The candidate loses the
critical route. The host keeps the baseline.

[Run with Plumbline](../README.md#run-with-plumbline) to inspect the
decision. The demo shows `release.critical` with score 0 and target 1.
The host uses `Plumbline.Assessment.passed?/1` to permit promotion and
`Plumbline.Assessment.climb/1` to show the gap. The tests correct the
critical response and collect fresh scores before they expect promotion.

## Important behavior

Require the planned case IDs in order and a pair of scores for every case.
A completed run can still have score errors. A partial average cannot pass.
The candidate must answer the critical case correctly even when both
versions previously had the same score. The assessment distinguishes a
missing critical case from a failed score.

Duplicate IDs and expired deadlines prevent target work. A loss of baseline
accounting prevents challenger execution.

## Limits

The fixture expresses one local release rule. Tune returns evidence and does not deploy code.

## Core Fit and Gaps

Tune pairs score evidence and retains incomplete results. The host owns release criteria and deployment.

[Chapter index](../README.md) · [Previous](../04_05_background_evaluation/README.md)
