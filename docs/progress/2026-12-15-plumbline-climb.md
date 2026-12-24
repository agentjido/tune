# Tune quality climb

Run the checks from the Tune root. This local trial uses Tune 0.5.1,
the sibling checkout of Plumbline 0.1.0, Elixir 1.20.5 and OTP 29.
Checkpoint `aac3328` recorded the installation. The first assessment
reached Tested. The documentation changes reached Type checked with
93.78% coverage, 100% Doctor coverage and no API tests.

The following six steps extend this trial. Plumbline still has five
standards. [Tune's configuration](../../.plumbline.exs) enables package
structure under Documented and six independent checks after Type checked.
Use `mix plumbline --agent` for the last matching report. Use
`mix plumbline --only STEP --agent` to run one step now. The step names in
order are `api`, `examples`, `usage_rules`, `components`, `obligations` and
`performance`. The examples and obligations also run in the ordinary suite.
Count them only once when reporting the number of unique tests.

| Order | Requirement | How to check it | Observed result |
| --- | --- | --- | --- |
| 1 | The public declarations of [Tune](../../test/plumbline/tune_test.exs) and [Tune.Program](../../test/plumbline/tune/program_test.exs) match the reviewed tests. | Run `mix test test/plumbline`. Require both tests. | Both passed. The contracts cover 33 declarations, including four callbacks. |
| 2 | Each numbered lesson has a matching test that runs offline. | Run `mix plumbline.package_rules` and `mix test.examples --trace`. Compare paths under `examples/NN_*/NN_MM_*/` with executed tests under `test/examples/`. Ignore excluded tests. | 58 tests passed across all 30 lessons. |
| 3 | The [usage rules](../../usage-rules.md) appear in the Mix package file list. The sample scores one saved answer with zero model calls. | Run `mix plumbline --only usage_rules` and execute the example below. | Both passed. No archive was built. |
| 4 | Both required [components](../../README.md#components) have unique names, ownership descriptions and local pages. | Run `mix plumbline --only components`. | Both passed. Page links also resolved. |
| 5 | Each required module has a written obligation and a passing test. | Run `mix plumbline --only obligations` and the two tagged commands below. Require one executed test per ID. | Both tests passed. The step matches Markdown IDs to executed tests. ExUnit checks behavior. |
| 6 | Verify replay under load and measure a fixed workload. | Run the [performance tests](../../test/perf/replay_test.exs) below. Require two executed tests. | Four concurrent runs verified 4,000 ordered IDs and scores. The 500-row median was 3.751 ms. |

## Reproduce the checks

Run `mix plumbline.ci` first. Then read `mix plumbline` and
`mix plumbline.climb`. CI exited 0. It ran 452 ordinary tests, then two API
tests. Coverage stayed at 93.78% with a 90% minimum. Doctor reported 100%
for function docs, module docs and specifications. Dialyzer found zero
errors. The measured standard was Type checked. No lock was adopted.

Run the following checks separately. Keep the usage example local and
review it before execution.

```sh
mix docs --warnings-as-errors
bash .github/scripts/check-docs.sh
mix run --no-start -e 'File.read!("usage-rules.md") |> String.split("```") |> Enum.at(1) |> String.replace_prefix("elixir", "") |> Code.eval_string()'
mix test --only obligation:tune.replay.I1
mix test --only obligation:tune.program.I1
mix test --only load --only bench test/perf --trace
```

The documentation build and release link checks passed. The two
[replay](../../test/contracts/tune/replay.obligations.md) and
[program](../../test/contracts/tune/program.obligations.md) obligations use
ExUnit tags. A missing tag can select zero tests. Check the count even
when the command exits 0. This trial uses no Covenant runtime.

The default test run excludes the performance tags. The performance step
runs them separately in Plumbline CI. Each replay uses a local score, two workers and
zero model calls. The load test requires four 1,000-row runs to finish
within 30 seconds. The benchmark discards one warm-up, then measures
five 500-row evaluations. The samples were 3731, 3795, 3751, 3779 and
3732 microseconds. The local trial limit of 50 ms for the median detects
large slowdowns. Recheck it on the target hardware before using it in CI.

## Inspect a change

Use `git diff aac3328` for tracked edits and `git status --short` to find
new files. For a public API failure, inspect the declaration diff before
editing a contract. In an isolated check, changing the expected name of
`Tune.verify/1` and the `Tune.Program.signature/1` callback in memory
produced a removal and an addition for each. No source edits were needed.

The API tests can detect changes while they exist. Removing a test is
not protected by a lock. The local dependency requires the sibling
Plumbline checkout. This trial did not change hosted CI or publish a release.
