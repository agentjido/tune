defmodule Tune.AgentTrace do
  @moduledoc """
  Validates a redacted version 1 agent row for replay. Only listed fields survive.
  The host must authorize the contents of text fields before export. Arguments are
  discarded unless the caller supplies `arguments: true`.
  """
  alias Tune.Case
  alias Tune.Input

  @text Input.nonblank_string()
  @names Zoi.array(@text)
  @input %{task: @text, user_input: @text, context: Zoi.string() |> Zoi.optional()}
  @meta %{
    format_version: Zoi.literal(1),
    group: @text |> Zoi.optional(),
    agent_id: @text,
    definition_version: @text,
    session_id: @text,
    turn_id: @text,
    execution_id: @text,
    trial: Zoi.integer() |> Zoi.positive(),
    evidence_complete: Zoi.boolean()
  }
  @policy %{
    required_tools: @names |> Zoi.default([]),
    forbidden_tools: @names |> Zoi.default([]),
    tool_order: @names |> Zoi.default([]),
    max_tool_calls: Zoi.integer() |> Zoi.min(0) |> Zoi.optional()
  }
  @expected Map.merge(@policy, %{
              checks: Zoi.map() |> Zoi.optional(),
              reference: @text |> Zoi.optional(),
              topics: @names |> Zoi.optional(),
              tool_calls: Zoi.array(Zoi.map()) |> Zoi.optional(),
              outcome: @text |> Zoi.optional(),
              response: @text |> Zoi.optional(),
              rubric: @text |> Zoi.optional()
            })
  @output %{
    response: @text,
    status: @text,
    errors: @names |> Zoi.default([]),
    retrieved_contexts: @names |> Zoi.optional(),
    turns: @names |> Zoi.optional()
  }
  @call %{
    name: @text,
    status: @text |> Zoi.optional(),
    call_id: @text |> Zoi.optional(),
    seq: Zoi.integer() |> Zoi.min(0) |> Zoi.optional(),
    round: Zoi.integer() |> Zoi.min(0) |> Zoi.optional(),
    duration_ms: Zoi.integer() |> Zoi.min(0) |> Zoi.optional()
  }

  @doc """
  Import a decoded ATIF-v1.8 trajectory into a host row with matching session ID.
  Pass a map from call IDs to verified "ok" or "error" results. Unknown outcomes
  keep evidence incomplete. Raw message content and arguments are discarded.
  """
  @spec from_atif(term(), map(), map()) :: {:ok, map()} | {:error, Exception.t()}
  def from_atif(trace, row, statuses \\ %{}),
    do: Tune.AgentTrace.ATIF.import_row(trace, row, statuses)

  @doc "Returns an allowlisted replay row. Missing calls always mean incomplete evidence."
  @spec parse(term(), keyword()) :: {:ok, map()} | {:error, Exception.t()}
  def parse(row, opts \\ []) do
    with {:ok, opts} <-
           Input.options(
             Zoi.keyword([arguments: Zoi.boolean() |> Zoi.default(false)],
               unrecognized_keys: :error
             ),
             opts,
             :agent_trace
           ),
         :ok <- unambiguous(row),
         {:ok, fields} <-
           fields(row, %{
             id: @text,
             input: Zoi.map(),
             expected: Zoi.map(),
             output: Zoi.map(),
             metadata: Zoi.map()
           }),
         {:ok, input} <- fields(fields.input, @input),
         {:ok, expected} <- fields(fields.expected, @expected),
         {:ok, expected} <- reference_calls(expected, Keyword.get(opts, :arguments, false)),
         {:ok, meta} <- fields(fields.metadata, @meta),
         {:ok, output} <- fields(fields.output, @output),
         {:ok, calls} <-
           parse_calls(
             Case.field(fields.output, :tool_calls),
             Keyword.get(opts, :arguments, false)
           ) do
      meta = %{
        meta
        | evidence_complete:
            meta.evidence_complete and is_list(calls) and output.status != "unknown" and
              Case.field(fields.output, :evidence_complete, true) == true
      }

      bounded(%{
        fields
        | input: input,
          expected: expected,
          metadata: meta,
          output: Map.put(output, :tool_calls, calls)
      })
    end
  end

  @doc false
  @spec calls(Tune.Case.t(), term()) :: {:ok, list()} | {:error, Exception.t()}
  def calls(%Case{metadata: metadata}, output) when is_map(output) do
    with :ok <- unambiguous(output),
         :ok <- unambiguous(Map.take(metadata, [:evidence_complete, "evidence_complete"])),
         true <- Case.field(metadata, :evidence_complete, true) == true,
         true <- Case.field(output, :evidence_complete, true) == true,
         true <- Case.field(output, :status) != "unknown",
         {:ok, calls} when is_list(calls) <- parse_calls(Case.field(output, :tool_calls), true) do
      {:ok, calls}
    else
      _ -> invalid("complete tool evidence is required")
    end
  end

  def calls(_, _), do: invalid("tool evidence is unavailable")

  @doc false
  @spec policy(map()) :: {:ok, map()} | {:error, Exception.t()}
  def policy(expected) do
    with :ok <- unambiguous(expected), do: fields(expected, @policy)
  end

  @doc false
  @spec unambiguous(term()) :: :ok | {:error, Exception.t()}
  def unambiguous(data) do
    if unique_keys?(data), do: :ok, else: invalid("conflicting or invalid field names")
  end

  defp unique_keys?(map) when is_map(map) and not is_struct(map) do
    Enum.all?(map, fn {k, v} -> valid_key?(map, k) and unique_keys?(v) end)
  end

  defp unique_keys?(list) when is_list(list), do: Enum.all?(list, &unique_keys?/1)
  defp unique_keys?(v), do: not is_struct(v)

  defp valid_key?(map, k) when is_atom(k), do: not Map.has_key?(map, Atom.to_string(k))
  defp valid_key?(_, k), do: is_binary(k)

  defp reference_calls(%{tool_calls: items} = expected, arguments?) do
    with {:ok, calls} <- parse_calls(items, arguments?),
         do: {:ok, %{expected | tool_calls: calls}}
  end

  defp reference_calls(expected, _), do: {:ok, expected}

  defp parse_calls(nil, _), do: {:ok, nil}

  defp parse_calls(calls, arguments?) do
    if is_list(calls) and Enum.count_until(calls, 129) <= 128 do
      parse_call_list(calls, arguments?)
    else
      invalid("tool_calls must be a list of at most 128 calls")
    end
  end

  defp parse_call_list(calls, arguments?) do
    schema =
      if arguments? == true,
        do: Map.put(@call, :arguments, Zoi.map() |> Zoi.optional()),
        else: @call

    Enum.reduce_while(calls, {:ok, []}, fn item, {:ok, acc} ->
      case fields(item, schema) do
        {:ok, call} -> {:cont, {:ok, [call | acc]}}
        error -> {:halt, error}
      end
    end)
    |> ordered()
  end

  defp ordered({:ok, reverse}) do
    calls = Enum.reverse(reverse)
    seqs = for %{seq: seq} <- calls, do: seq

    if seqs == Enum.sort(Enum.uniq(seqs)),
      do: {:ok, calls},
      else: invalid("expected increasing tool sequences")
  end

  defp ordered(error), do: error

  defp fields(value, schema) when is_map(value) do
    case Zoi.parse(Zoi.map(schema), Input.fields(value, Map.keys(schema))) do
      {:ok, result} -> {:ok, result}
      {:error, errors} -> invalid(Input.format(errors))
    end
  end

  defp fields(_, _), do: invalid("expected a map")

  defp bounded(row) do
    if byte_size(JSON.encode!(row)) <= 65_536,
      do: {:ok, row},
      else: invalid("agent row exceeds 64 KiB")
  rescue
    _ -> invalid("agent row must contain JSON values")
  end

  @doc false
  @spec invalid(String.t()) :: {:error, Exception.t()}
  def invalid(message),
    do: {:error, Tune.Error.Invalid.Input.exception(message: message, errors: [])}
end
