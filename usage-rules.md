# Using Tune

## Score saved outputs offline

Use `Tune.replay/1` when you already have responses. Give each case a stable
ID. Pass a local scoring function and set the model call budget to zero.

```elixir
rows = [%{id: "ticket-1", input: "Refund", expected: "billing", output: "billing"}]

study =
  rows
  |> Tune.replay()
  |> Tune.score(:exact, fn row, output -> if output == row.expected, do: 1, else: 0 end)
  |> Tune.limit(model_calls: 0)

{:ok, report} = Tune.evaluate(study)
true = report.complete?
%{count: 1, mean: 1.0} = Tune.Evaluation.summary(report, :exact)
0 = map_size(report.calls)
```

In application code, handle `{:error, reason}` before reading a report.
Check `complete?`, `stop_reason` and the score count. A failed metric can
leave a case without a score. Do not treat a missing value as a zero.

## Search and verify

Use `Tune.new/2` for a runnable target. The builder returns a new study on
each call. Keep the returned value. Use separate training, validation and
test inputs. Reserve test data for the final comparison. Use `Tune.verify/1`
to evaluate the selected candidate and `Tune.dump_verified/1` to export it.
If the result is `:keep_baseline`, retain the current target. The
`Tune.tune/1`, `Tune.compare/3` and `Tune.dump/1` steps export a winner
without this check. Use them to inspect each stage.

## Implement a program

Use the four callbacks in `Tune.Program`. Give each parameter a stable
string name. Keep the parameter kind and schema when replacing it.
Return the updated execution state on success and on failure. Keep
credentials and provider configuration in the host application.
