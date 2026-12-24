# Tune as a Plumbline reference package

Use this checkout with its sibling Plumbline repository. Run the commands
from the Tune root with Elixir 1.20 and OTP 29. Resolve the development
and test dependencies with `mix deps.get`. No provider credentials are needed.
The starting point is the [six-step climb](2026-12-15-plumbline-climb.md).

## Add one dependency at a time

After each change, run `mix plumbline.ci`, `mix plumbline` and
`mix plumbline.climb` in that order. Read the failed check's output.
Repair the first gap and repeat the same commands. Do not update a snapshot
or lower a threshold to clear a failure. Use `mix plumbline --agent` for
the compact report. The six focused checks use `mix plumbline --only STEP --agent`.

| Addition | Focused check | Observed result | Plumbline after repairs |
| --- | --- | --- | --- |
| StreamData 1.4.0 | `mix test test/property` | 100 generated artifact round trips and 100 generated stepped integer spaces passed with fixed seeds 75 and 76. | Type checked, 93.78% coverage, no repairs |
| ExSlop 0.4.5 | `credo.extra` in `mix plumbline.ci` | Fixed six list checks and one key lookup. All 10 selected rules passed. | Type checked, 93.78%, no repairs |
| ExDNA 1.6.0 | `mix ex_dna --max-clones 0` | Five duplicates reduced to zero across 138 files. Shared optimizer validation, adapter errors and judge errors. | Type checked, 93.80%, no repairs |
| Covenant 0.2.0 | `mix covenant.check` | Both active obligations passed. Credo failed on the shared fixture. Added its module description and repeated CI. | Type checked, 93.77%, no repairs |
| Reach 2.8.4 | `mix reach.check --arch` | All 138 files passed. A separate two-file fixture failed on a forbidden call from a space to the UI. Reach missed that call when both modules shared one file. | Type checked, 93.77%, no repairs |
| Benchee 1.5.1 | `mix test test/perf --only bench --only load --seed 0` | 3.49 ms median in the focused run. The load test passed. | Type checked, 93.77%, no repairs |

## What Tune requires

[Tune's configuration](../../.plumbline.exs) names ExSlop, ExDNA, Covenant
and Reach explicitly after the trial. A missing tool must fail the check.
The [property tests](../../test/property/tune_property_test.exs) use
StreamData. The [performance tests](../../test/perf/replay_test.exs) use
Benchee. Both packages are test dependencies. Native Mix supplies the coverage result.
ExCoveralls was added after this trial for optional local exports.

- Check the [API declarations](../../test/plumbline) for Tune and Tune.Program.
  Keep the [components](../../README.md#components) and [usage rules](../../usage-rules.md)
  consistent with the public interface.
- Run the example tests and check both contracts. Covenant checks the bindings
  for [saved replay](../../test/contracts/tune/replay.obligations.md) and
  [host callbacks](../../test/contracts/tune/program.obligations.md).
  Plumbline also requires both IDs. Deleting an obligation cannot clear its failure.
- Inspect the [Reach rules](../../.reach.exs) before changing dependencies.
  The five named groups must stay independent of the UI. Spaces and adapters
  must also stay independent of the optimizers. The rules cover those groups only.
- Run `mix test test/perf --only bench --only load --seed 0` for local timings.
  Four concurrent replays must finish 1,000 rows each within 30 seconds.
  Each benchmark sample uses 500 rows. Benchee checks the result after each
  sample, outside the timed code. The median of five samples must be under
  50 ms. Both tests check row order, scores and zero model calls.
  Compare timings on the same hardware under similar load.

## Read the result

Run `mix plumbline.ci` after edits. The report and climb commands read
the matching local result. A pass covers the enabled checks in this checkout.
It does not establish that hosted CI runs them. No Plumbline lock was accepted.

The ordinary suite includes the two properties. The example and obligation
steps repeat selected tests. Do not add their counts to the ordinary total.
The API and performance tests run separately.

Mix reported two advisories for the existing Phoenix LiveView 1.2.16
dependency during installation. Review them separately. This run did not
change that dependency or check the full advisory database.

## Inspect coverage

Run `mix plumbline --only coverage` or append `--agent` for JSON.
The focused run reported 6,053 covered lines out of 6,455 (93.77%).
The threshold is 90%. The XML adapter had 16 missed lines. Inspect the
corresponding branches and add tests for observable behavior.

Run `mix coverage.json` only for tools that need ExCoveralls JSON.
The test-only alias writes `cover/excoveralls.json` with source and
line counts. Keep this file local. It excludes examples and test support.
ExCoveralls reported 93.9% with its own filters. Only the native Mix
percentage counts toward the ladder.
