defmodule Tune.Scores.ToolCalls do
  @moduledoc """
  One-to-one ordered or unordered tool matching. Accuracy requires an exact
  sequence or multiset. F1 gives partial credit. Argument checks use exact JSON
  equality. Every reference must include arguments when enabled.
  """
  @behaviour Tune.Score
  alias Tune.AgentTrace
  alias Tune.Case

  defstruct metric: :accuracy, ordered: true, arguments: false

  @type t :: %__MODULE__{metric: :accuracy | :f1, ordered: boolean(), arguments: boolean()}

  @impl true
  def score(%{metric: metric, ordered: ordered, arguments: args}, row, output)
      when metric in [:accuracy, :f1] and is_boolean(ordered) and is_boolean(args) do
    with {:ok, actual} <- AgentTrace.calls(row, output),
         {:ok, wanted} <- AgentTrace.calls(%Case{id: row.id, input: nil}, row.expected),
         true <- not args or Enum.all?(wanted, &Map.has_key?(&1, :arguments)) do
      a = Enum.map(actual, &key(&1, args))
      b = Enum.map(wanted, &key(&1, args))
      hits = matches(a, b, ordered)
      total = length(a) + length(b)

      %{
        score: value(metric, hits, total),
        details: %{matched: hits, attempted: length(a), expected: length(b)}
      }
    else
      false -> AgentTrace.invalid("reference tool arguments are required")
      error -> error
    end
  rescue
    _ -> AgentTrace.invalid("arguments must be JSON values")
  end

  def score(_, _, _), do: AgentTrace.invalid("invalid tool matching options")

  defp key(call, false), do: call.name
  defp key(%{name: name, arguments: args}, true), do: {name, JSON.decode!(JSON.encode!(args))}
  defp key(_, true), do: :missing

  defp matches(a, b, false), do: length(a) - length(a -- b)

  defp matches(a, b, true) do
    a |> List.myers_difference(b) |> Keyword.get_values(:eq) |> Enum.map(&length/1) |> Enum.sum()
  end

  defp value(_, _, 0), do: 1.0
  defp value(:accuracy, hits, total), do: if(2 * hits == total, do: 1.0, else: 0.0)
  defp value(:f1, hits, total), do: 2 * hits / total
end
