defmodule Tune.UI.Inspection do
  @moduledoc false

  alias Tune.Comparison
  alias Tune.Evaluation
  alias Tune.UI.Run

  @doc "Aligns two evaluation runs and marks incomplete comparisons."
  @spec pair(term(), term()) :: {:ok, map()} | {:error, String.t()}
  def pair(
        %Run{mode: :evaluate, result: %Evaluation{} = a} = left,
        %Run{mode: :evaluate, result: %Evaluation{} = b} = right
      ) do
    with :ok <- compatible(left, right),
         {:ok, ids, same?} <- align(a.observations, b.observations) do
      split = hd(left.evidence.splits)
      report = Comparison.build(split, Enum.map(ids, &%{id: &1}), left.evidence.scores, a, b)
      {:ok, %{report | complete?: report.complete? and same?}}
    end
  end

  def pair(_, _), do: {:error, "Select two finished evaluations."}

  @doc "Checks whether two runs can be compared by case."
  @spec comparable?(term(), term()) :: boolean()
  def comparable?(
        %Run{mode: :evaluate, result: %Evaluation{} = a} = left,
        %Run{mode: :evaluate, result: %Evaluation{} = b} = right
      ) do
    compatible(left, right) == :ok and
      match?({:ok, _, _}, align(a.observations, b.observations))
  end

  def comparable?(_, _), do: false

  defp compatible(left, right) do
    signature = &Map.take(&1.evidence, [:recipe, :splits, :scores, :selector, :checks])

    cond do
      left.id == right.id ->
        {:error, "Select two different runs."}

      not is_map(left.evidence) or not is_map(right.evidence) ->
        {:error, "Run evidence is missing. Run both evaluations again."}

      judges(left) != judges(right) ->
        {:error, "The judge models and settings must match."}

      signature.(left) != signature.(right) ->
        {:error, "The recipe, split and metrics must match."}

      true ->
        :ok
    end
  end

  defp judges(run) do
    Map.filter(run.evidence.models, fn {role, _} -> String.starts_with?(role, "judge (") end)
  end

  defp align(a, b) do
    left = Map.new(a, &{&1.id, reference(&1)})
    right = Map.new(b, &{&1.id, reference(&1)})
    shared = Map.keys(left) |> Enum.filter(&Map.has_key?(right, &1))

    cond do
      map_size(left) != length(a) or map_size(right) != length(b) ->
        {:error, "Each case and trial must have a unique ID."}

      shared == [] ->
        {:error, "These runs have no matching cases."}

      Enum.any?(shared, &(left[&1] !== right[&1])) ->
        {:error, "Matching cases have different inputs or expected answers."}

      true ->
        ids = Enum.uniq(Enum.map(a ++ b, & &1.id))
        {:ok, ids, length(ids) == length(shared)}
    end
  end

  defp reference(observation) do
    row = observation.metadata.case
    {row.input, row.expected, row.metadata[:group]}
  end

  @doc "Groups comparison trials by case and orders them by trial number."
  @spec cases(map()) :: [map()]
  def cases(report) do
    trials =
      Enum.map(report.case_ids, fn key ->
        pair = Map.fetch!(report.rows, key)

        row =
          case pair.baseline || pair.challenger do
            nil -> %{input: "Missing evidence", metadata: %{}}
            side -> side.metadata.case
          end

        {id, trial} = identity(row.metadata, key)

        %{
          key: key,
          id: id,
          number: trial,
          input: row.input,
          outcome: outcome(Enum.map(pair.metrics, fn {_, m} -> m.status end))
        }
      end)

    grouped = Enum.group_by(trials, & &1.id)

    for first <- Enum.uniq_by(trials, & &1.id) do
      group = Enum.sort_by(grouped[first.id], & &1.number)

      %{
        id: first.id,
        title: title(first.input),
        trials: group,
        outcome: outcome(Enum.map(group, & &1.outcome))
      }
    end
  end

  defp identity(%{case_id: id, trial: n, format_version: 1}, key)
       when is_binary(id) and is_integer(n) do
    if "#{id}##{n}" == key, do: {id, n}, else: {key, 1}
  end

  defp identity(_, key), do: {key, 1}

  @doc "Returns the first trial that matches the selected outcome."
  @spec matching_trial(map(), term(), map(), String.t()) :: map() | nil
  def matching_trial(entry, status, report, recipe) do
    Enum.find(entry.trials, &matches?(&1, status, report, recipe))
  end

  defp matches?(_, "", _, _), do: true

  defp matches?(trial, "failed", report, recipe),
    do: verdict(report.rows[trial.key].challenger, recipe) == :fail

  defp matches?(trial, "changed", report, _) do
    pair = report.rows[trial.key]

    pair.baseline != nil and pair.challenger != nil and
      pair.baseline.output !== pair.challenger.output
  end

  defp matches?(trial, status, _, _), do: to_string(trial.outcome) == status

  defp outcome(statuses) do
    Enum.find([:error, :unpaired, :regressed, :improved], :tied, &(&1 in statuses))
  end

  defp title(%{task: question}) when is_binary(question), do: question
  defp title(%{user_input: text}) when is_binary(text), do: text
  defp title(%{"user_input" => text}) when is_binary(text), do: text
  defp title(%{"input" => input}) when is_binary(input), do: input
  defp title(text) when is_binary(text), do: text
  defp title(other), do: inspect(other, limit: 5, printable_limit: 140)

  @doc "Classifies one observation using the recipe scoring rules."
  @spec verdict(map() | nil, String.t()) :: atom()
  def verdict(nil, _), do: :missing
  def verdict(%{status: state}, _) when state != :ok, do: state
  def verdict(%{score_errors: errors}, _) when map_size(errors) > 0, do: :error

  def verdict(%{scores: scores}, recipe) do
    case recipe do
      "agent_traces" ->
        binary_verdict(scores[:completed])

      kind when kind in ["structured_prompt", "saved_responses"] ->
        if scores[:assertion] == 0,
          do: :fail,
          else: binary_verdict(scores[:exact_match] || scores[:normalized_match])

      "routing" ->
        binary_verdict(scores[:accuracy])

      _ ->
        binary_verdict(scores[:exact_match])
    end
  end

  defp binary_verdict(score) when score == 1, do: :pass
  defp binary_verdict(score) when score == 0, do: :fail
  defp binary_verdict(_), do: :scored

  @doc "Formats the outcome counts for an evaluation."
  @spec summary(map(), String.t()) :: String.t()
  def summary(evaluation, recipe), do: summary_from(evaluation.observations, recipe)

  @doc "Counts passing observations or reports the total for ungraded results."
  @spec summary_from(list(), String.t()) :: String.t()
  def summary_from(observations, recipe) do
    counts = Enum.frequencies_by(observations, &verdict(&1, recipe))
    total = length(observations)

    if Map.has_key?(counts, :pass) or Map.has_key?(counts, :fail) do
      "#{Map.get(counts, :pass, 0)} / #{total} passed"
    else
      "#{total} observations"
    end
  end
end
