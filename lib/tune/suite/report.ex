defmodule Tune.Suite.Report do
  @moduledoc false
  alias Tune.Score.Judge

  @doc "Returns the most severe check outcome, with errors first."
  @spec status(list()) :: :error | :incomplete | :fail | :pass
  def status(checks) do
    values = Enum.map(checks, & &1.status)
    Enum.find([:error, :incomplete, :fail], :pass, &(&1 in values))
  end

  @doc "Aggregates trial outcomes by case and group and calculates the suite budget."
  @spec summarize(list(), atom(), term(), keyword()) :: map()
  def summarize(rows, mode, signature, opts) do
    cases =
      rows
      |> Enum.group_by(& &1.id)
      |> Enum.sort()
      |> Enum.map(fn {id, items} ->
        totals = totals(items)
        Map.merge(totals, %{id: id, group: hd(items).group, passed: pass?(totals, opts[:policy])})
      end)

    groups = rows |> Enum.group_by(& &1.group) |> Map.new(fn {k, rs} -> {k, totals(rs)} end)

    %{
      format_version: 1,
      mode: mode,
      signature: signature,
      rows: rows,
      cases: cases,
      groups: groups,
      totals: totals(rows),
      passed: Enum.all?(cases, & &1.passed),
      budget: length(rows) * opts[:model_calls]
    }
  end

  defp totals(rows) do
    counts = Enum.frequencies_by(rows, & &1.status)
    incomplete = Map.get(counts, :incomplete, 0)
    errors = Map.get(counts, :error, 0)
    n = length(rows)

    calls =
      Enum.reduce(rows, %{}, fn row, acc -> Map.merge(acc, row.calls, fn _, a, b -> a + b end) end)

    %{
      trials: n,
      passes: Map.get(counts, :pass, 0),
      failures: Map.get(counts, :fail, 0),
      errors: errors,
      incomplete: incomplete,
      coverage: (n - incomplete - errors) / n,
      calls: calls
    }
  end

  defp pass?(%{coverage: coverage}, _) when coverage < 1, do: false
  defp pass?(t, :all), do: t.passes == t.trials
  defp pass?(t, :any), do: t.passes > 0
  defp pass?(t, :majority), do: 2 * t.passes > t.trials
  defp pass?(t, {:minimum, fraction}), do: t.passes / t.trials >= fraction

  @doc "Pairs matching trials from two compatible suite reports."
  @spec compare(map(), map()) :: {:ok, map()} | {:error, term()}
  def compare(left, right) do
    with {:ok, a} <- index(left),
         {:ok, b} <- index(right),
         true <- a.signature == b.signature,
         keys = Enum.sort(Enum.uniq(Map.keys(a.rows) ++ Map.keys(b.rows))),
         true <- Enum.all?(keys, &compatible?(a.rows[&1], b.rows[&1])) do
      pairs = Enum.map(keys, &pair(&1, a.rows[&1], b.rows[&1]))
      {:ok, comparison(pairs, b.passed)}
    else
      _ -> Judge.invalid("invalid, duplicate or incompatible suite results")
    end
  rescue
    _ -> Judge.invalid("invalid saved report")
  end

  defp index(report) do
    with %{
           "format_version" => 1,
           "rows" => [_ | _] = rows,
           "signature" => sig,
           "passed" => passed
         }
         when is_binary(sig) and is_boolean(passed) <- JSON.decode!(JSON.encode!(report)),
         true <- Enum.all?(rows, &valid?/1),
         indexed = Map.new(rows, &{{&1["id"], &1["trial"]}, &1}),
         true <- map_size(indexed) == length(rows) do
      {:ok, %{rows: indexed, signature: sig, passed: passed}}
    else
      _ -> :error
    end
  end

  defp valid?(%{"id" => id, "trial" => n, "reference" => ref, "checks" => [_ | _] = checks}) do
    is_binary(id) and is_integer(n) and n > 0 and is_binary(ref) and
      Enum.all?(checks, &valid_check?/1) and
      length(Enum.uniq_by(checks, & &1["metric"])) == length(checks)
  end

  defp valid?(_), do: false

  defp valid_check?(%{
         "metric" => name,
         "threshold" => threshold,
         "direction" => direction,
         "score" => score,
         "status" => status
       }) do
    is_binary(name) and is_number(threshold) and direction in ["maximize", "minimize"] and
      status in ["pass", "fail", "incomplete", "error"] and
      (is_number(score) or status in ["incomplete", "error"])
  end

  defp valid_check?(_), do: false

  defp compatible?(nil, _), do: true
  defp compatible?(_, nil), do: true

  defp compatible?(left, right),
    do: left["reference"] == right["reference"] and contracts(left) == contracts(right)

  defp contracts(row),
    do: Enum.map(row["checks"], &Map.take(&1, ["metric", "threshold", "direction"]))

  defp pair({id, n}, nil, _), do: %{id: id, trial: n, status: :missing_left, deltas: []}
  defp pair({id, n}, _, nil), do: %{id: id, trial: n, status: :missing_right, deltas: []}

  defp pair({id, n}, a, b) do
    deltas = Enum.zip_with(a["checks"], b["checks"], &delta/2)
    complete = Enum.all?(deltas, &is_number(&1.delta))

    %{
      id: id,
      trial: n,
      status: if(complete, do: :paired, else: :incomplete),
      deltas: deltas,
      left_turn: a["turn_id"],
      right_turn: b["turn_id"],
      group: b["group"]
    }
  end

  defp delta(a, b) do
    result = %{
      metric: a["metric"],
      left: a["score"],
      right: b["score"],
      delta: nil,
      regressed: false
    }

    if a["status"] in ["pass", "fail"] and b["status"] in ["pass", "fail"] do
      diff = b["score"] - a["score"]
      worse = if a["direction"] == "maximize", do: diff < 0, else: diff > 0

      %{
        result
        | delta: diff,
          regressed: worse or (a["status"] == "pass" and b["status"] == "fail")
      }
    else
      result
    end
  end

  defp comparison(pairs, passed) do
    paired = Enum.count(pairs, &(&1.status == :paired))
    missing = Enum.count(pairs, &(&1.status in [:missing_left, :missing_right]))

    regressions =
      for row <- pairs,
          d <- row.deltas,
          d.regressed,
          do: %{id: row.id, trial: row.trial, metric: d.metric, delta: d.delta}

    values =
      for row <- pairs, d <- row.deltas, is_number(d.delta), do: {d.metric, row.id, d.delta}

    metrics =
      values
      |> Enum.group_by(&elem(&1, 0))
      |> Map.new(fn {metric, items} -> {metric, stats(items)} end)

    %{
      pairs: pairs,
      paired: paired,
      total: length(pairs),
      missing: missing,
      incomplete: length(pairs) - paired - missing,
      regressions: regressions,
      metrics: metrics,
      coverage: paired / length(pairs),
      passed: passed and paired == length(pairs) and regressions == []
    }
  end

  defp stats(items) do
    means =
      items |> Enum.group_by(&elem(&1, 1), &elem(&1, 2)) |> Map.values() |> Enum.map(&mean/1)

    n = length(means)
    avg = mean(means)
    %{cases: n, trials: length(items), mean: avg, interval_95: interval(means, n, avg)}
  end

  defp mean(xs), do: Enum.sum(xs) / length(xs)
  defp interval(_, n, _) when n < 30, do: nil

  defp interval(xs, n, avg) do
    sum = Enum.reduce(xs, 0.0, fn v, acc -> acc + (v - avg) * (v - avg) end)
    half = 1.96 * :math.sqrt(sum / ((n - 1) * n))
    [avg - half, avg + half]
  end
end
