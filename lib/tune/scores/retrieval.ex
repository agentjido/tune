defmodule Tune.Scores.Retrieval do
  @moduledoc """
  Binary relevance at k. Set `metric` to `:precision`, `:recall`, `:reciprocal_rank`
  or `:ndcg`. Compare ordered `output.retrieved_ids` with `expected.relevant_ids`.
  Repeated results use a rank but only the first occurrence can earn credit.
  """
  @behaviour Tune.Score
  alias Tune.Score.Judge
  @enforce_keys [:metric, :k]
  defstruct [:metric, :k]

  @type t :: %__MODULE__{
          metric: :precision | :recall | :reciprocal_rank | :ndcg,
          k: pos_integer()
        }

  @impl true
  def score(%{metric: metric, k: k}, row, output)
      when is_integer(k) and k > 0 and metric in [:precision, :recall, :reciprocal_rank, :ndcg] do
    relevant = Judge.field(row.expected, :relevant_ids)
    found = Judge.field(output, :retrieved_ids)

    if Judge.valid_contexts?(relevant) and (found == [] or Judge.valid_contexts?(found)) do
      wanted = MapSet.new(relevant)
      ranks = ranks(Enum.take(found, k), wanted)
      count = MapSet.size(wanted)
      %{score: value(metric, ranks, k, count), details: %{ranks: ranks, relevant: count}}
    else
      Judge.invalid("expected retrieved IDs and at least one relevant ID")
    end
  end

  def score(_, _, _), do: Judge.invalid("invalid ranking metric or cutoff")

  defp ranks(items, relevant) do
    items
    |> Enum.with_index(1)
    |> Enum.uniq_by(&elem(&1, 0))
    |> Enum.filter(&MapSet.member?(relevant, elem(&1, 0)))
    |> Enum.map(&elem(&1, 1))
  end

  defp value(:precision, ranks, k, _), do: length(ranks) / k
  defp value(:recall, ranks, _, n), do: length(ranks) / n
  defp value(:reciprocal_rank, [], _, _), do: 0.0
  defp value(:reciprocal_rank, [first | _], _, _), do: 1 / first
  defp value(:ndcg, ranks, k, n), do: dcg(ranks) / dcg(1..min(k, n))

  defp dcg(ranks),
    do: Enum.reduce(ranks, 0.0, fn rank, total -> total + 1 / :math.log2(rank + 1) end)
end
