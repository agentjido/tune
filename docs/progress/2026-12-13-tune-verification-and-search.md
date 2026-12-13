# Tune verification and search checks

[Roadmap](../plans/2026-12-13-tune-verification-and-search.md)

At eb54492, a two-value grid selected 1 on the validation row. Reusing that
row for the test produced a +1 change. An independent case gave −1.
Both comparisons said complete. A callback with GEPA returned an unsupported
target error. These were local runs with no model requests.

## V1

The first full run found five failures in lesson 04_06. Its validation ticket
was also in the holdout. A separate invoice input fixes the lesson and keeps
all five release checks. All 12 focused checks passed. The scripted predictor
spent three target calls across validation and test. A limit of two blocked
test execution. A live grid winner now rejects the reused input. Saved
artifacts omit input hashes, so they need a host check for data separation.

## V2

All ten existing reflective tests passed. Nine verification and host tests
passed. A scripted proposal changed the lookup score from zero to one.
The proposal contained the selected feedback. The tests rejected exposure
of private inputs, output, other feedback and target fields. A fresh host
kept its own private field when it loaded the learned instruction.

## V3

All 14 callback and reflective checks passed. Three uninterrupted iterations
and a pause after the first followed by resume made six proposal calls total.
The two searches produced identical candidate IDs, notes, winner and counts.
Changes to the train set, target, seed and call allowance were refused without
a request. Checkpoints are private values for one BEAM instance. They cannot
recover a stopped VM.

## V4

Eleven focused tests passed. Synthetic ATIF-v1.8 data covered copied context,
refusal, retry, missing outcomes, duplicate and unmatched results, session
mismatch and secret removal. A returned result requires independent host
verification. On a four-row classification fixture accuracy was 1/2 and
macro F1 was 2/9. The repeated-token case scored 2/3.

## V5

The [offline benchmark](../../examples/04_eval/04_07_agent_evidence/README.md)
reported 14 host executions with grid and 18 with GEPA. Each evaluated two
candidates. GEPA made one scripted proposal request. Both strategies produced
a test score of 1, an answer change of 0 and a tool completion change of +1
over two matched tickets. The four focused example tests passed.
The [notebook](../../guides/api/verify-a-search.livemd) cells ran against
the local test build. The example chose threshold 60 and rejected a reused
input. LiveView render tests checked history and artifact changes. The full
suite passed on Elixir 1.18.4 and 1.20.4. Unit coverage on 1.20.5 was 91.83%.

## Final checks

At b53fed7 a typed GEPA program also resumed with the same iteration
history and managed call totals. The exported JSON omitted the checkpoint
and test credential. A trace with copied history alone no longer counts
as a current agent run.

| Local check | Result |
| --- | --- |
| Elixir 1.18.4 with OTP 27.3.4.12, seed 42 | 415 tests passed. All 54 examples passed separately. |
| Elixir 1.20.4 with OTP 29.1.2, seed 17 | 415 tests passed. All 54 examples passed separately. |
| Unit coverage on 1.20.4, seed 42 | 299 unit tests passed, 91.82% library line coverage. |
| Quality on 1.20.5 | Format, compilation with warnings as errors, strict Credo and Dialyzer passed. |
| Documentation on 1.20.4 | ExDoc with warnings as errors and generated link checks passed. |
| Dependency boundary | No change to declared dependencies or the lock. The production tree excludes Imp, Jido and Jidoka. |

The local checks used scripted replies, synthetic traces and rendered
LiveView output. They do not establish live model effectiveness, visual
layout in a browser, crash recovery across VM restarts or compatibility
with every ATIF producer.
