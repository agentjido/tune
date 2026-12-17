defmodule Tune.Scores.ToolUseCorrectness do
  @moduledoc """
  Scores four equally weighted checks on attempted tools. Use `%Tune.Scores.ToolUseCorrectness{}`.
  An empty policy retains the legacy 1.0 and sets `details.empty_policy`.
  """
  @behaviour Tune.Score
  alias Tune.AgentTrace
  defstruct []

  @type t :: %__MODULE__{}

  @impl true
  def score(_, row, output) do
    with {:ok, rules} <- AgentTrace.policy(row.expected),
         {:ok, calls} <- AgentTrace.calls(row, output) do
      names = Enum.map(calls, & &1.name)
      max_calls = rules[:max_tool_calls]

      checks = %{
        required_tools: rules.required_tools -- names == [],
        forbidden_tools: Enum.all?(rules.forbidden_tools, &(&1 not in names)),
        tool_order: ordered?(names, rules.tool_order),
        max_tool_calls: is_nil(max_calls) or length(names) <= max_calls
      }

      empty = Enum.all?(rules, fn {_, v} -> v == [] end)

      %{
        score: Enum.count(checks, &elem(&1, 1)) / 4,
        details: %{checks: checks, empty_policy: empty, count: length(names)}
      }
    end
  end

  defp ordered?(_, []), do: true
  defp ordered?([], _), do: false
  defp ordered?([h | rest], [h | wanted]), do: ordered?(rest, wanted)
  defp ordered?([_ | rest], wanted), do: ordered?(rest, wanted)
end

defmodule Tune.Scores.ToolSuccess do
  @moduledoc "Requires a successful completion for every required tool occurrence."
  @behaviour Tune.Score
  alias Tune.AgentTrace
  defstruct []

  @type t :: %__MODULE__{}

  @impl true
  def score(_, row, output) do
    with {:ok, %{required_tools: [_ | _] = required}} <- AgentTrace.policy(row.expected),
         {:ok, calls} <- AgentTrace.calls(row, output),
         true <- Enum.all?(calls, &Map.has_key?(&1, :status)) do
      success = for call <- calls, call.status in ["ok", "success", "completed"], do: call.name
      missing = required -- success
      %{score: if(missing == [], do: 1.0, else: 0.0), details: %{missing_count: length(missing)}}
    else
      {:error, _} = error -> error
      _ -> AgentTrace.invalid("required_tools and tool status are required")
    end
  end
end
