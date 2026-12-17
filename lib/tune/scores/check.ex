defmodule Tune.Scores.Check do
  @moduledoc """
  Deterministic pass (1) or fail (0). A path selects a JSON field using
  string keys or zero-based array indexes. Supply trusted regular expressions
  in code. Only `:json` decodes a string as JSON.
  """
  @behaviour Tune.Score
  alias Tune.Score.Judge
  @enforce_keys [:kind, :value]
  defstruct [:kind, :value, path: []]

  @type t :: %__MODULE__{kind: atom(), value: term(), path: [String.t() | non_neg_integer()]}

  @impl true
  def score(%{kind: kind, value: expected, path: path}, _, output) do
    with {:ok, root} <- decode(kind, output),
         {:ok, value} <- select(root, path),
         passed when is_boolean(passed) <- check(kind, value, expected) do
      %{score: if(passed, do: 1, else: 0), details: %{passed: passed, check: kind}}
    else
      _ -> Judge.invalid("invalid check, missing field or incompatible value")
    end
  end

  defp decode(:json, value) when is_binary(value), do: JSON.decode(value)
  defp decode(_, value), do: {:ok, value}

  defp select(value, []), do: {:ok, value}

  defp select(map, [key | rest]) when is_map(map) and is_atom(key) do
    with {:ok, next} <- Tune.Input.fetch(map, key), do: select(next, rest)
  end

  defp select(map, [key | rest]) when is_map(map) and is_binary(key) do
    with {:ok, next} <- Map.fetch(map, key), do: select(next, rest)
  end

  defp select(list, [index | rest]) when is_list(list) and is_integer(index) and index >= 0 do
    with {:ok, next} <- Enum.fetch(list, index), do: select(next, rest)
  end

  defp select(_, _), do: :error

  defp check(kind, value, expected) when kind in [:equal, :json], do: value === expected

  defp check(:latency_ms, ms, limit)
       when is_number(ms) and ms >= 0 and is_number(limit) and limit >= 0, do: ms <= limit

  defp check(_, text, _) when not is_binary(text), do: :error

  defp check(kind, text, value) do
    if String.valid?(text), do: compare(kind, text, value), else: :error
  end

  defp compare(:prefix, text, s) when is_binary(s), do: String.starts_with?(text, s)
  defp compare(:suffix, text, s) when is_binary(s), do: String.ends_with?(text, s)
  defp compare(:regex, text, %Regex{} = pattern), do: Regex.match?(pattern, text)
  defp compare(:graphemes, text, range), do: within(String.length(text), range)
  defp compare(:words, text, range), do: within(length(String.split(text)), range)

  defp compare(:edit_distance, text, {target, limit})
       when is_binary(target) and is_integer(limit) and limit >= 0 do
    a = String.graphemes(text)
    b = String.graphemes(target)
    if length(a) * length(b) <= 1_000_000, do: distance(a, b) <= limit, else: :error
  end

  defp compare(kind, text, values) when kind in [:contains_any, :contains_all, :contains_none] do
    if Judge.valid_contexts?(values), do: contains(kind, text, values), else: :error
  end

  defp compare(_, _, _), do: :error

  defp contains(:contains_all, text, items), do: Enum.all?(items, &String.contains?(text, &1))
  defp contains(:contains_any, text, items), do: String.contains?(text, items)
  defp contains(:contains_none, text, items), do: not String.contains?(text, items)

  defp within(count, {lo, hi}) when is_integer(lo) and lo >= 0 and is_integer(hi) and hi >= lo,
    do: count in lo..hi

  defp within(_, _), do: :error

  defp distance(a, b) do
    a
    |> Enum.with_index(1)
    |> Enum.reduce(Enum.to_list(0..length(b)), fn {char, i}, [corner | top] ->
      {_, _, reverse} =
        Enum.zip(b, top)
        |> Enum.reduce({corner, i, [i]}, fn {other, above}, {diagonal, left, acc} ->
          cost = if char == other, do: diagonal, else: min(diagonal, min(above, left)) + 1
          {above, cost, [cost | acc]}
        end)

      Enum.reverse(reverse)
    end)
    |> List.last()
  end
end
