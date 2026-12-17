defmodule Tune.AgentTrace.ATIF do
  @moduledoc false

  alias Tune.AgentTrace
  alias Tune.Case

  @gaps ~w(unmatched_tool_result uncaptured_tool_arguments uncaptured_model_request uncaptured_model_response)
  @max_steps 512

  @doc "Converts an ATIF trace into a case with tool call evidence and execution status."
  @spec import_row(term(), map(), map()) :: {:ok, map()} | {:error, Exception.t()}
  def import_row(trace, row, statuses) when is_map(row) and is_map(statuses) do
    with :ok <- AgentTrace.unambiguous(row),
         %{"schema_version" => "ATIF-v1.8", "session_id" => session, "steps" => [_ | _] = steps} <-
           trace,
         true <- is_binary(session) and is_list(steps) and length(steps) <= @max_steps,
         true <- :erlang.external_size(trace) <= 1_048_576,
         true <- Tune.Artifact.Generic.json_safe?(trace),
         %{} = metadata <- Case.field(row, :metadata),
         ^session <- Case.field(metadata, :session_id),
         %{} = output <- Case.field(row, :output),
         false <- Map.has_key?(output, :tool_calls) or Map.has_key?(output, "tool_calls"),
         {:ok, calls} <- collect(steps, statuses),
         true <- Enum.all?(Map.keys(statuses), &Map.has_key?(calls.by_id, &1)) do
      complete = calls.current_agent and calls.complete and finished?(trace)
      output = Map.put(output, :tool_calls, Enum.reverse(calls.items))
      row = row |> Map.delete("output") |> Map.put(:output, output)

      with {:ok, parsed} <- AgentTrace.parse(row) do
        {:ok, update_in(parsed.metadata.evidence_complete, &(&1 and complete))}
      end
    else
      _ -> invalid()
    end
  end

  def import_row(_, _, _), do: invalid()

  defp finished?(%{"extra" => %{"terminal_event" => "run_finished"} = extra}) do
    diagnostics = Map.get(extra, "diagnostics", [])

    is_list(diagnostics) and
      Enum.all?(diagnostics, fn entry ->
        is_map(entry) and not Enum.any?(@gaps, &Map.has_key?(entry, &1))
      end)
  end

  defp finished?(_), do: false

  defp collect(steps, statuses) do
    initial = %{by_id: %{}, items: [], complete: true, current_agent: false}

    steps
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, initial}, fn
      {%{"step_id" => n, "is_copied_context" => true}, n}, {:ok, %{current_agent: false}} = acc ->
        {:cont, acc}

      {%{"step_id" => n} = step, n}, {:ok, acc} ->
        case add_step(step, statuses, acc) do
          {:ok, next} -> {:cont, {:ok, next}}
          error -> {:halt, error}
        end

      _, _ ->
        {:halt, invalid()}
    end)
  end

  defp add_step(step, statuses, acc) do
    with true <- step["source"] in ["agent", "system", "user"],
         true <- Map.get(step, "is_copied_context", false) == false,
         calls when is_list(calls) <- Map.get(step, "tool_calls", []),
         true <- length(calls) + map_size(acc.by_id) <= 128,
         true <- calls == [] or step["source"] == "agent",
         %{} = observation <- Map.get(step, "observation", %{}),
         results when is_list(results) <- Map.get(observation, "results", []),
         true <- Enum.all?(results, &match?(%{"source_call_id" => id} when is_binary(id), &1)),
         indexed = Map.new(results, &{&1["source_call_id"], &1}),
         true <- map_size(indexed) == length(results),
         {:ok, next} <- add_calls(calls, indexed, statuses, acc),
         true <- Enum.all?(Map.keys(indexed), &Map.has_key?(next.by_id, &1)),
         false <- Enum.any?(Map.keys(indexed), &Map.has_key?(acc.by_id, &1)) do
      {:ok, %{next | current_agent: acc.current_agent or step["source"] == "agent"}}
    else
      _ -> invalid()
    end
  end

  defp add_calls(calls, results, statuses, initial) do
    Enum.reduce_while(calls, {:ok, initial}, fn call, {:ok, acc} ->
      with %{"tool_call_id" => id, "function_name" => name} when is_binary(id) <- call,
           false <- Map.has_key?(acc.by_id, id),
           {:ok, status} <- resolve(call, results[id], statuses[id]) do
        item = %{name: name, call_id: id, seq: map_size(acc.by_id) + 1, status: status}

        next = %{
          acc
          | items: [item | acc.items],
            by_id: Map.put(acc.by_id, id, true),
            complete: acc.complete and status != "unknown"
        }

        {:cont, {:ok, next}}
      else
        _ -> {:halt, invalid()}
      end
    end)
  end

  defp resolve(call, result, verified) do
    declared = outcome(call)
    observed = outcome(result)

    cond do
      declared != nil and observed != nil and declared != observed -> invalid()
      observed == "result" and verified in ["ok", "error"] -> {:ok, verified}
      verified != nil -> invalid()
      observed in ["refused", "auth_refused", "not_sent"] -> {:ok, "error"}
      true -> {:ok, "unknown"}
    end
  end

  defp outcome(%{"extra" => %{"outcome" => status}}), do: status
  defp outcome(_), do: nil
  defp invalid, do: AgentTrace.invalid("invalid or conflicting ATIF evidence")
end
