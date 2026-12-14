defmodule Tune.UI.Recipes.AgentTraces do
  @moduledoc "Replays redacted agent trials with deterministic checks."
  @behaviour Tune.UI.Recipe

  alias Tune.AgentTrace
  alias Tune.Input
  alias Tune.Scores.ToolSuccess
  alias Tune.Scores.ToolUseCorrectness
  alias Tune.UI.RecipeInput

  @config Zoi.map(%{"revision" => Input.nonblank_string()})

  @impl true
  def id, do: "agent_traces"
  @impl true
  def label, do: "Agent traces"
  @impl true
  def description, do: "Check saved answers, tool use and successful completion. No model calls."
  @impl true
  def default_config, do: %{"revision" => "Agent"}

  @impl true
  def normalize_config(config) do
    Input.definition(@config, Map.merge(default_config(), config), "agent settings")
  end

  @impl true
  def normalize_data(data) do
    with {:ok, rows} <- RecipeInput.rows(Map.get(data, :test, []), :test, &AgentTrace.parse/1) do
      keys = Enum.map(rows, &{&1.id, &1.metadata.trial})

      if length(Enum.uniq(keys)) == length(keys),
        do: {:ok, %{test: rows}},
        else: Input.invalid("test data contains a duplicate case ID and trial number")
    end
  end

  @impl true
  def build(study) do
    pipeline =
      study.data.test
      |> Enum.map(&trial/1)
      |> Tune.replay()
      |> Tune.score(:answer, &answer/2)
      |> Tune.score(:tools, %ToolUseCorrectness{})
      |> Tune.score(:success, &success/2)
      |> Tune.score(:completed, &completed/2)
      |> Tune.select(:completed)

    {:ok, pipeline}
  end

  @impl true
  def preview_input(_study), do: Input.invalid("agent traces have no target prompt")

  defp trial(row) do
    %{
      row
      | id: "#{row.id}##{row.metadata.trial}",
        metadata: Map.put(row.metadata, :case_id, row.id)
    }
  end

  defp answer(row, output) do
    case row.expected[:response] || row.expected[:reference] do
      nil -> Input.invalid("provide an expected response or reference")
      text -> if text == output.response, do: 1, else: 0
    end
  end

  defp success(%{expected: %{required_tools: []}} = row, output) do
    with {:ok, _} <- AgentTrace.calls(row, output), do: 1
  end

  defp success(row, output) do
    with %{score: score} <- ToolSuccess.score(%ToolSuccess{}, row, output), do: score
  end

  defp completed(row, output) do
    with value when is_number(value) <- answer(row, output),
         %{score: policy} <- ToolUseCorrectness.score(%ToolUseCorrectness{}, row, output),
         success when is_number(success) <- success(row, output) do
      if output.status == "completed" and value == 1 and policy == 1 and success == 1,
        do: 1,
        else: 0
    end
  end
end
