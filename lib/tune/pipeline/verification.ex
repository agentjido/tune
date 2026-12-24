defmodule Tune.Pipeline.Verification do
  @moduledoc false

  alias Tune.Case
  alias Tune.Dataset
  alias Tune.Error
  alias Tune.Program
  alias Tune.RunLimits
  alias Tune.Score.Selector
  alias Tune.Search.Study

  @doc "Searches and evaluates the selected candidate on held-out data."
  @spec run(Tune.t()) :: {:ok, Tune.Verification.t()} | {:error, Exception.t()}
  def run(%{runner: :replay}), do: invalid("saved rows support evaluation only")

  def run(tune) do
    limits =
      Map.merge(tune.limits, %{
        expires_at: RunLimits.expiration(tune.limits[:deadline]),
        cancel: tune.cancel
      })

    with {:ok, _} <- Selector.compile(tune.scores, tune.selector),
         {:ok, signature} <- signature(tune),
         {:ok, data} <- snapshot(tune.data, signature, limits, splits(tune.data), :raw),
         frozen = %{tune | data: data},
         {:ok, search} <- Tune.tune(remaining(frozen, limits, [])),
         :ok <- complete(search.complete?, :search),
         {:ok, validation} <-
           Tune.compare(remaining(frozen, limits, [search]), search, split: :validation),
         :ok <-
           complete(valid?(validation.baseline) and valid?(validation.challenger), :validation),
         improved = improved?(validation),
         target = if(improved, do: search.value, else: tune.target),
         stages = [search, validation.baseline, validation.challenger],
         final = remaining(%{frozen | target: target}, limits, stages),
         {:ok, test} <- Tune.evaluate(final),
         :ok <- complete(valid?(test), :test) do
      {:ok,
       %Tune.Verification{
         selected: if(improved, do: :candidate, else: :baseline),
         value: target,
         search: search,
         validation: validation,
         test: test,
         calls: calls([test | stages])
       }}
    else
      {:stopped, reason} -> invalid("verification stopped: #{reason}")
      error -> error
    end
  rescue
    error in [Error.Invalid.Dataset, Error.Invalid.Definition] -> {:error, error}
  end

  @doc "Exports the selected value only when the verification evidence is complete."
  @spec dump(Tune.Verification.t() | map()) ::
          {:ok, Tune.Artifact.t()} | :keep_baseline | {:error, Exception.t()}
  def dump(%{
        selected: selected,
        value: value,
        search: %Tune.Result{complete?: true, stop_reason: reason} = search,
        validation: %Tune.Comparison{split: :validation, complete?: true} = validation,
        test: test,
        calls: counts
      })
      when reason in [:completed, :patience, :target_score] do
    stages = [validation.baseline, validation.challenger, test]

    with true <- Enum.all?(stages, &valid?/1),
         true <- Enum.all?([search | stages], &Tune.Score.valid_calls?(&1.calls)),
         true <- counts == calls([search | stages]) do
      case {selected, improved?(validation)} do
        {:baseline, false} -> :keep_baseline
        {:candidate, true} when value === search.value -> export(search)
        _ -> invalid("inconsistent verification selection")
      end
    else
      _ -> invalid("incomplete verification evidence")
    end
  end

  def dump(_), do: invalid("expected a complete Tune.verify/1 report")

  defp export(%{metadata: %{strategy: strategy}, best: best} = search)
       when strategy in [:grid, :genetic, :gepa] do
    case best do
      %Tune.Candidate{value: value, parameters: params}
      when value === search.value and params === search.parameters ->
        Tune.dump(search)

      _ ->
        invalid("inconsistent winning parameters")
    end
  end

  defp export(search), do: Tune.dump(search)

  defp improved?(validation),
    do: validation.challenger.selected_score > validation.baseline.selected_score

  defp signature(%{runner: nil, target: program}), do: Program.signature(program)
  defp signature(_), do: {:ok, nil}

  defp complete(true, _), do: :ok
  defp complete(false, stage), do: invalid("#{stage} failed or was incomplete")

  defp valid?(%Tune.Evaluation{
         complete?: true,
         eligible?: true,
         stop_reason: :completed,
         selected_score: score,
         observations: [_ | _] = rows
       })
       when is_number(score),
       do: Enum.all?(rows, &match?(%{status: :ok}, &1))

  defp valid?(_), do: false

  defp remaining(tune, limits, stages) do
    counts = calls(stages)

    remaining =
      if limits.expires_at,
        do: Map.put(tune.limits, :deadline, RunLimits.remaining(limits.expires_at)),
        else: tune.limits

    remaining = remaining_calls(tune, remaining, counts)

    %{tune | limits: remaining}
  end

  defp remaining_calls(tune, %{model_calls: limit} = limits, counts) do
    left = max(0, limit - Enum.sum(Map.values(counts)))

    if is_function(tune.runner, 2) and Study.callback_mode(left, counts, tune.scores) == :callback do
      Map.delete(limits, :model_calls)
    else
      Map.put(limits, :model_calls, left)
    end
  end

  defp remaining_calls(_tune, limits, _counts), do: limits

  defp calls(stages) do
    Enum.reduce(stages, %{}, fn stage, acc ->
      Map.merge(acc, stage.calls, fn _, a, b -> a + b end)
    end)
  end

  defp splits(data),
    do:
      if(Map.has_key?(data, :train), do: [:train, :validation, :test], else: [:validation, :test])

  @doc "Freezes the selected splits and rejects overlapping inputs."
  @spec snapshot(map(), Tune.Signature.t() | nil, map(), list(), atom()) ::
          {:ok, map()} | {:stopped, atom()} | {:error, Exception.t()}
  def snapshot(data, signature, limits, splits, mode) do
    Enum.reduce_while(splits, {:ok, %{}, MapSet.new()}, fn split, {:ok, frozen, seen} ->
      with {:ok, factory} <- Dataset.factory(data, split),
           {:ok, rows, false} <- Dataset.snapshot(factory, split, limits),
           {:ok, cases} <- Case.compare_rows(signature, rows),
           {:ok, seen} <- unique(rows, cases, split, seen) do
        {:cont, {:ok, Map.put(frozen, split, if(mode == :raw, do: rows, else: cases)), seen}}
      else
        {:ok, _, true} -> {:halt, invalid("#{split} data exceeds the case limit")}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, frozen, _} -> {:ok, frozen}
      error -> error
    end
  end

  defp unique(rows, cases, split, seen) do
    Enum.zip(rows, cases)
    |> Enum.reduce_while({:ok, seen}, fn {raw, row}, {:ok, acc} ->
      key = digest(row)
      explicit = is_map(raw) and (Map.has_key?(raw, :id) or Map.has_key?(raw, "id"))
      id = {:id, row.id}

      cond do
        MapSet.member?(acc, key) -> {:halt, invalid("reused input in #{split}")}
        explicit and MapSet.member?(acc, id) -> {:halt, invalid("reused case ID in #{split}")}
        explicit -> {:cont, {:ok, acc |> MapSet.put(key) |> MapSet.put(id)}}
        true -> {:cont, {:ok, MapSet.put(acc, key)}}
      end
    end)
  end

  @doc "Returns the set of input digests used to detect overlap."
  @spec inputs(list()) :: MapSet.t()
  def inputs(rows), do: MapSet.new(rows, &digest/1)

  defp digest(row) do
    :crypto.hash(:sha256, :erlang.term_to_binary(row.input, [:deterministic]))
  end

  @doc "Rejects test inputs previously seen during search."
  @spec check_test(atom(), term(), list()) :: :ok | {:error, Exception.t()}
  def check_test(:test, %Tune.Result{metadata: %{seen_inputs: seen}}, rows) do
    if Enum.any?(rows, &MapSet.member?(seen, digest(&1))),
      do: invalid("test input was used during search"),
      else: :ok
  end

  def check_test(_, _, _), do: :ok

  defp invalid(message), do: {:error, Error.Invalid.Definition.exception(message: message)}
end
