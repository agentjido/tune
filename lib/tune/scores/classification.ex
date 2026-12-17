defmodule Tune.Scores.Classification do
  @moduledoc """
  Exact label accuracy and per-class precision, recall and F1 for single-label tasks.
  Accepts a label or a map with a label field. Reports include predicted-only labels.
  """
  @behaviour Tune.Score
  alias Tune.Score.Judge
  defstruct []

  @type t :: %__MODULE__{}

  @impl true
  def score(_, row, output) do
    with {:ok, expected} <- Judge.text(row.expected, :label),
         {:ok, predicted} <- Judge.text(output, :label) do
      if expected == predicted, do: 1, else: 0
    end
  end

  @doc "Summarizes a nonempty list of {expected, predicted} string pairs."
  @spec report(list()) :: {:ok, map()} | {:error, Exception.t()}
  def report([_ | _] = pairs) do
    if Enum.all?(pairs, &valid?/1) do
      {actual, predicted} = Enum.unzip(pairs)
      support = Enum.frequencies(actual)
      counts = Enum.frequencies(predicted)
      matches = for {a, a} <- pairs, do: a
      hits = Enum.frequencies(matches)

      labels = Map.keys(Map.merge(support, counts))

      classes =
        Map.new(labels, fn key ->
          n = Map.get(support, key, 0)
          p = Map.get(counts, key, 0)
          tp = Map.get(hits, key, 0)

          {key,
           %{support: n, precision: tp / max(p, 1), recall: tp / max(n, 1), f1: 2 * tp / (n + p)}}
        end)

      macro_f1 =
        classes |> Map.values() |> Enum.map(& &1.f1) |> Enum.sum() |> Kernel./(length(labels))

      {:ok, %{accuracy: length(matches) / length(pairs), macro_f1: macro_f1, classes: classes}}
    else
      invalid()
    end
  end

  def report(_), do: invalid()

  defp valid?({a, b}) do
    Enum.all?([a, b], &(is_binary(&1) and String.valid?(&1) and String.trim(&1) != ""))
  end

  defp valid?(_), do: false
  defp invalid, do: Judge.invalid("expected nonempty label pairs")
end
