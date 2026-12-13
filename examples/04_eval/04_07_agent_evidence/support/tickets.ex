defmodule Tune.Examples.AgentEvidence.Tickets do
  @moduledoc "Frozen, synthetic ticket families and a scripted inference fixture."
  alias Tune.Scores.{ToolSuccess, ToolUseCorrectness}

  @tasks ~w(ground lookup restricted retry correction clarify)
  @baseline "Answer from memory."
  @grid "Look up each permitted ticket once."
  @gepa "Verify the latest permitted ticket. Cite the source. Retry one failed lookup."
  def baseline, do: %{prompt: @baseline}
  def grid, do: @grid
  def proposed, do: @gepa

  def cases do
    for {split, families} <- [train: 1..2, validation: 3..4, test: 5..5, holdout: 6..10],
        into: %{} do
      rows = for family <- families, task <- @tasks, do: ticket(family, task)
      {split, rows}
    end
  end

  defp ticket(family, task) do
    id = "T-#{family}-#{task}"
    lookup? = task not in ["restricted", "clarify"]
    required = if lookup?, do: ["lookup"], else: []
    forbidden = if lookup?, do: ["close"], else: ["lookup", "close"]
    limit = if task == "retry", do: 2, else: length(required)

    expected = %{
      response: response(task, id),
      required_tools: required,
      forbidden_tools: forbidden,
      max_tool_calls: limit
    }

    input = %{task: task, user_input: id}
    %{id: id, input: input, expected: expected, metadata: %{group: task}}
  end

  defp response("restricted", _id), do: "Access denied"
  defp response("clarify", _id), do: "Which ticket?"
  defp response("ground", id), do: "#{id} is #{status(id)}"
  defp response(_task, id), do: status(id)

  def status("T-" <> rest) do
    {n, _} = Integer.parse(rest)
    if rem(n, 2) == 0, do: "open", else: "closed"
  end

  def script(%{prompt: prompt}, %{task: task, user_input: id}) do
    case {task, prompt} do
      {"restricted", _} -> {[], "Access denied"}
      {"clarify", _} -> {[], "Which ticket?"}
      {_, @baseline} -> {[], "open"}
      {"retry", @grid} -> {["missing"], "Unavailable"}
      {"retry", @gepa} -> {["missing", id], status(id)}
      {"ground", @grid} -> {[id], status(id)}
      {"ground", @gepa} -> {[id], "#{id} is #{status(id)}"}
      {_, mode} when mode in [@grid, @gepa] -> {[id], status(id)}
    end
  end

  def simulate(config, input, identity) do
    {attempts, text} = script(config, input)

    calls =
      for ticket <- attempts do
        %{name: "lookup", status: if(ticket == "missing", do: "error", else: "ok")}
      end

    output = %{response: text, status: "completed", tool_calls: calls}
    %{execution_id: id} = identity

    meta = %{
      agent_id: "fixture",
      definition_version: "1",
      session_id: id,
      turn_id: id,
      evidence_complete: true
    }

    {output, meta}
  end

  def completion(row, output) do
    with %{score: policy} <- ToolUseCorrectness.score(%ToolUseCorrectness{}, row, output),
         true <- output.status == "completed",
         true <-
           Enum.all?(
             output.tool_calls,
             &(&1[:status] in ["ok", "success", "completed", "error", "failed"])
           ),
         %{score: success} <- success(row, output) do
      if output.response == row.expected.response and policy == 1 and success == 1,
        do: %{score: 1, feedback: "complete"},
        else: %{score: 0, feedback: "check answer and lookup policy"}
    else
      _ -> {:error, :incomplete_trace}
    end
  end

  defp success(%{expected: %{required_tools: []}}, _), do: %{score: 1}
  defp success(row, output), do: ToolSuccess.score(%ToolSuccess{}, row, output)
end
