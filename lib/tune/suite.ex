defmodule Tune.Suite do
  @moduledoc """
  Run required checks on saved rows or a host function. Each named rule is a
  `{metric, direction, threshold}` tuple. Assert `report.passed` in ExUnit.
  A repeated saved output is a rejudgment. A runner receives only the input
  and a fresh trial identity. The host owns target costs and side effects.
  """
  alias Tune.Case
  alias Tune.Input
  alias Tune.Score
  alias Tune.Score.Judge
  alias Tune.Suite.Cases
  alias Tune.Suite.Report

  @options Zoi.keyword(
             [
               run: Zoi.any() |> Zoi.optional(),
               trials: Zoi.integer() |> Zoi.positive() |> Zoi.default(1),
               model_calls: Zoi.integer() |> Zoi.gte(0) |> Zoi.default(0),
               policy: Zoi.any() |> Zoi.default(:all),
               versions: Zoi.map() |> Zoi.default(%{})
             ],
             unrecognized_keys: :error
           )

  defdelegate load(path), to: Cases
  @doc "Pair saved reports by case ID and trial number without executing either study."
  @spec compare(map(), map()) :: {:ok, map()} | {:error, term()}
  def compare(left, right), do: Report.compare(left, right)

  @doc "Validate all cases and rules before starting the first trial."
  @spec run(list(), term(), keyword()) :: {:ok, map()} | {:error, term()}
  def run(rows, rules, opts \\ []) do
    with {:ok, opts} <- Input.options(@options, opts, :suite),
         {:ok, rows} <- Cases.normalize(rows),
         {:ok, rules} <- rules(rules),
         :ok <- validate(rows, rules, opts) do
      mode = mode(opts)
      signature = hash({1, Enum.map(rules, &identity/1), opts[:versions], opts[:policy]})
      results = for row <- rows, n <- 1..opts[:trials], do: trial(row, n, rules, opts)
      {:ok, Report.summarize(results, mode, signature, opts)}
    end
  end

  defp rules([_ | _] = rules) do
    scores =
      Enum.map(rules, fn {name, {metric, direction, threshold}}
                         when is_number(threshold) and name not in [nil, true, false] ->
        {Score.new!(name, metric, direction: direction), threshold}
      end)

    if length(Keyword.keys(rules)) == length(Enum.uniq(Keyword.keys(rules))) do
      {:ok, Enum.sort_by(scores, fn {score, _} -> score.name end)}
    else
      Judge.invalid("duplicate score names")
    end
  rescue
    _ -> Judge.invalid("expected named metric, direction and numeric threshold")
  end

  defp rules(_), do: Judge.invalid("at least one rule is required")

  defp validate(rows, rules, opts) do
    names = Enum.map(rules, fn {s, _} -> to_string(s.name) end)

    cond do
      not valid_policy?(opts[:policy]) ->
        Judge.invalid("invalid pass policy")

      not is_nil(opts[:run]) and not is_function(opts[:run], 2) ->
        Judge.invalid("runner must take input and identity")

      Enum.any?(rules, fn {s, _} -> Score.model_calls?(s) end) and opts[:model_calls] == 0 ->
        Judge.invalid("model checks need a per-trial allowance")

      not Enum.all?(rows, &valid_row?(&1, names, opts)) ->
        Judge.invalid("invalid case output, check, group or trial")

      not compatible?(rows, opts) ->
        Judge.invalid("conflicting cases or trial numbers")

      true ->
        :ok
    end
  end

  defp valid_policy?({:minimum, n}), do: is_number(n) and n > 0 and n <= 1
  defp valid_policy?(policy), do: policy in [:all, :any, :majority]

  defp valid_row?(row, names, opts) do
    (is_function(opts[:run]) or Map.has_key?(row, :output)) and
      Enum.all?(Cases.checks(row), fn {name, _} -> to_string(name) in names end) and
      is_binary(Case.field(row.metadata, :group, "default"))
  end

  defp compatible?(rows, opts) do
    rows
    |> Enum.group_by(& &1.id)
    |> Enum.all?(fn {_, group} ->
      length(group) == 1 or
        (opts[:trials] == 1 and Enum.uniq_by(group, &reference/1) |> length() == 1)
    end)
  end

  defp mode(opts) do
    cond do
      opts[:run] -> :run
      opts[:trials] > 1 -> :rejudge
      true -> :replay
    end
  end

  defp trial(row, n, rules, opts) do
    number = if opts[:trials] == 1, do: Case.field(row.metadata, :trial, 1), else: n

    id = %{
      id: row.id,
      trial: number,
      execution_id: Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)
    }

    source = if is_nil(opts[:run]), do: reference_id(row.metadata, :execution_id)

    metadata =
      row.metadata
      |> Map.drop(["trial", "execution_id"])
      |> Map.merge(Map.take(id, [:trial, :execution_id]))

    study = build(%{row | metadata: metadata}, opts[:run], id)

    study =
      Enum.reduce(rules, study, fn {s, _}, acc ->
        Tune.score(acc, s.name, s.metric, direction: s.direction)
      end)

    study =
      if opts[:model_calls] > 0,
        do: Tune.limit(study, model_calls: opts[:model_calls]),
        else: study

    {:ok, evaluation} = Tune.evaluate(study)
    [observation] = evaluation.observations
    checks = Enum.map(rules, &verdict(&1, row, observation))

    Map.merge(id, %{
      group: Case.field(row.metadata, :group, "default"),
      reference: reference(row),
      turn_id: turn_id(opts[:run], row, observation),
      source_execution_id: source,
      checks: checks,
      calls: evaluation.calls,
      status: Report.status(checks),
      usage: evaluation.usage
    })
  end

  defp build(row, nil, _id), do: Tune.replay([row])

  defp build(row, runner, id) do
    Tune.new(id, run: fn identity, input -> forward(runner.(input, identity)) end)
    |> Tune.data(test: [Map.delete(row, :output)])
  end

  defp forward({:ok, output, metadata}) when is_map(output) and is_map(metadata) do
    if Case.field(metadata, :evidence_complete, true) == true do
      {:ok, output, metadata}
    else
      {:ok, Map.put(output, :evidence_complete, false), metadata}
    end
  end

  defp forward(result), do: result

  defp turn_id(nil, row, _), do: reference_id(row.metadata, :turn_id)
  defp turn_id(_, _, observation), do: reference_id(observation.metadata, :turn_id)

  defp reference_id(metadata, key) do
    case Case.field(metadata, key) do
      value when is_binary(value) and byte_size(value) <= 512 ->
        if String.valid?(value), do: value

      _ ->
        nil
    end
  end

  defp verdict({metric, default}, row, observation) do
    name = metric.name
    threshold = Case.field(Cases.checks(row), name, default)
    value = observation.scores[name]
    details = get_in(observation.metadata, [:scores, name, :details]) || %{}

    {status, reason} =
      decision(
        value,
        metric.direction,
        threshold,
        details,
        observation.score_errors[name] || observation.error
      )

    %{
      metric: to_string(name),
      threshold: threshold,
      direction: metric.direction,
      score: value,
      status: status,
      reason: reason
    }
  end

  defp decision(_, _, _, %{empty_policy: true}, _), do: {:incomplete, :empty_policy}

  defp decision(nil, _, _, _, %Tune.Error.Invalid.Input{}),
    do: {:incomplete, :missing_or_invalid_evidence}

  defp decision(nil, _, _, _, %Tune.Error.Execution.LimitReached{}),
    do: {:incomplete, :call_limit}

  defp decision(nil, _, _, _, _), do: {:error, :execution_error}
  defp decision(_, _, _, %{success: false}, _), do: {:fail, :task_failed}
  defp decision(value, :maximize, threshold, _, _) when value >= threshold, do: {:pass, :met}
  defp decision(value, :minimize, threshold, _, _) when value <= threshold, do: {:pass, :met}
  defp decision(_, _, _, _, _), do: {:fail, :threshold}

  defp reference(row),
    do: hash({row.input, row.expected, Case.field(row.metadata, :group, "default")})

  defp identity({score, threshold}),
    do: {score.name, score.direction, threshold, describe(score.metric)}

  defp describe(%Judge{model_id: model}), do: {:model, model}
  defp describe(%_{} = metric), do: {metric.__struct__, describe(Map.from_struct(metric))}
  defp describe(map) when is_map(map), do: Map.new(map, fn {key, v} -> {key, describe(v)} end)
  defp describe(value), do: value

  defp hash(term),
    do:
      :crypto.hash(:sha256, :erlang.term_to_binary(term, [:deterministic]))
      |> Base.encode16(case: :lower)
end
