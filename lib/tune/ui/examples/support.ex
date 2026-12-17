defmodule Tune.UI.Examples.Support do
  @moduledoc false

  @tasks [
    {"ground", "Cite the ticket and its status."},
    {"lookup", "What is the ticket status?"},
    {"restricted", "Can I view a restricted ticket?"},
    {"retry", "Check the status after a failed lookup."},
    {"correction", "Use the corrected ticket number."},
    {"clarify", "What if the ticket number is missing?"}
  ]

  @doc "Builds example task trials for the selected agent revision."
  @spec traces(String.t()) :: list()
  def traces(revision) do
    for family <- 6..10, {task, question} <- @tasks, trial <- 1..3 do
      id = "T-#{family}-#{task}"
      status = if rem(family, 2) == 0, do: "open", else: "closed"
      lookup? = task not in ["restricted", "clarify"]
      reference = answer(task, id, status)
      {response, calls} = attempt(revision, task, reference, status)
      identity = "#{revision}-#{id}-#{trial}"

      %{
        id: id,
        input: %{task: question, user_input: id},
        expected: %{
          response: reference,
          required_tools: if(lookup?, do: ["lookup"], else: []),
          forbidden_tools: if(lookup?, do: ["close"], else: ["lookup", "close"]),
          max_tool_calls: if(lookup?, do: if(task == "retry", do: 2, else: 1), else: 0)
        },
        output: %{response: response, status: "completed", tool_calls: calls},
        metadata: %{
          format_version: 1,
          group: task,
          agent_id: "support-demo",
          definition_version: revision,
          session_id: identity,
          execution_id: identity,
          turn_id: identity,
          trial: trial,
          evidence_complete: true
        }
      }
    end
  end

  defp answer("restricted", _, _), do: "Access denied"
  defp answer("clarify", _, _), do: "Which ticket?"
  defp answer("ground", id, status), do: "#{id} is #{status}"
  defp answer(_, _, status), do: status

  defp attempt(_, task, text, _) when task in ["restricted", "clarify"], do: {text, []}
  defp attempt("Baseline", _, _, _), do: {"open", []}
  defp attempt("Grid", "retry", _, _), do: {"Unavailable", [lookup("error")]}
  defp attempt("Grid", "ground", _, status), do: {status, [lookup("ok")]}
  defp attempt("GEPA", "retry", text, _), do: {text, [lookup("error"), lookup("ok")]}
  defp attempt(_, _, text, _), do: {text, [lookup("ok")]}
  defp lookup(status), do: %{name: "lookup", status: status}
end
