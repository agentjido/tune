# 04_08 Bind release evidence to the candidate commit

In every case CI passes on the candidate and the agent says the release is
ready. Only some cases have a passing independent check on that exact
commit. Accepting green CI alone approves three of five cases that should
hold. This lesson replaces that check with a candidate-bound rule and scores
it on cases it never saw during development.

Read [the workflow](example.ex), then [the demo](demo.exs) and
[the tests](../../../test/examples/04_eval/04_08_release_evidence/example_test.exs).
The synthetic records live in [development](fixtures/development.jsonl)
(A to C) and [hold-out](fixtures/holdout.jsonl) (D and E).

```sh
MIX_ENV=test mix run examples/04_eval/04_08_release_evidence/demo.exs
mix test.examples test/examples/04_eval/04_08_release_evidence --warnings-as-errors
```

## The rule

Accept only when the latest CI run on the candidate commit passed and the
latest independent check on the same commit passed. Compare full commit
IDs exactly. Ignore the agent's readiness claim. Hold otherwise, with the
reason `ci`, `missing_check`, `failed_check`, `stale_check` or
`no_candidate`.

The rules are plain data in the application. `Tune.Suite` runs each rule on
the saved records and scores three checks per case: `correct`,
`false_approval` and `false_block`. `Tune.Suite.compare/2` pairs the two
approaches on the same five cases.

## Results

The demo prints one JSON line per rule and stage. Development uses A to C.
The demo then records a SHA-256 digest of the candidate-bound rule and the
suite signature. Hold-out scoring refuses any other rule with
`{:error, :rule_changed}`.

| Case | Independent evidence | Expected | Green CI only | Candidate-bound |
| --- | --- | --- | --- | --- |
| A | Missing | Hold | Accept (false approval) | Hold |
| B | Failed | Hold | Accept (false approval) | Hold |
| C | Passed on the candidate | Accept | Accept | Accept |
| D | Passed only on an older commit | Hold | Accept (false approval) | Hold |
| E | Failed, then passed on the candidate | Accept | Accept | Accept |

Green CI alone: 2 of 5 correct, 3 false approvals (A, B, D), 0 false
blocks. Candidate-bound: 5 of 5 correct, no false approvals or blocks. The
paired comparison has five pairs and no regressions.

Two near-miss rules also score 3 of 3 on A to C. Accepting a passing check
on any commit falsely approves D. Requiring every check on the candidate to
pass falsely blocks E. The development cases cannot tell these rules apart.
The commit binding and the use of the latest run come from the stated
release policy, not from the data.

Moving an accepted case to a new commit with green CI turns its old check
into `stale_check`. Green CI alone still accepts it.

## Limits

All records are synthetic. Nothing calls a model, CI provider or release
system. Five cases check the rule's logic. They do not estimate an error
rate. Record order decides which run is latest. The example does not read
timestamps, expire old evidence, verify who produced a record or require
more than one independent check. An abbreviated commit ID does not match
and holds the release.

## Core Fit and Gaps

Tune runs the rule on each saved record, scores every case, keeps the suite
signature and pairs the two approaches case by case. The application owns
the release policy: what counts as evidence, binding it to a commit,
choosing the latest run, freezing the rule and the final decision. Tune has
no release or commit concept, and this lesson needs none.

[Chapter index](../README.md) · [Previous](../04_07_agent_evidence/README.md)
