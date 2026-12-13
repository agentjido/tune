# Reproduce the host check

This is a test for Jidoka at revision `1b0825bf`. It runs outside Tune.
Use a disposable copy with the desktop test configuration and isolated
test database. The test resets storage. Keep all production credentials
and data outside the copy. Run the standard session and Turn history tests
with the original fixture configuration.

```sh
MIX_ENV=test mix test test/jidoka/runtime_session_test.exs test/jidoka/agent_turn_history_test.exs --seed 42
```

In the disposable copy only, change the `fixture/session-reply` target
in `config/test.exs` from `JidokaTest.Actions.SessionReply` to `TicketLookup`.
Put the following test in `test/tune_probe_test.exs`. The parent directory
of the copy must be a fresh scratch directory. The test writes four JSONL
files there. The fixture returns a synthetic status and has no external
effect. Mimic supplies the inference responses.

```sh
MIX_ENV=test mix test test/tune_probe_test.exs --seed 42
```

Check the [example exports](../../../examples/04_eval/04_07_agent_evidence/fixtures).
Expect different generated IDs and durations. Compare the outcomes, order
and status of each attempt. The [host guide](../../../guides/agent_evaluation.md)
shows how to validate a plain map at the export boundary.

```elixir
defmodule TicketLookup do
  use Jido.Action,
    name: "lookup",
    description: "Get ticket status",
    schema: Zoi.object(%{input: Zoi.string()}),
    output_schema: Zoi.object(%{output: Zoi.string()})

  def run(%{input: "T-1"}, _), do: {:ok, %{output: "open"}}
  def run(_, _), do: {:error, "missing ticket"}
end

defmodule TuneProbeTest do
  use Jidoka.StorageCase, async: false
  import Mimic
  alias Jidoka.Runtime

  defp reply(input) do
    expect(ReqLLM, :generate_text, fn model, context, _ ->
      {reason, message} =
        if input do
          call = ReqLLM.ToolCall.new(Jido.Id.uuid7(), "lookup", JSON.encode!(%{input: input}))
          {:tool_calls, ReqLLM.Context.assistant("", tool_calls: [call])}
        else
          {:stop, ReqLLM.Context.assistant("open")}
        end

      {:ok,
       %ReqLLM.Response{
         id: Jido.Id.uuid7(),
         model: model,
         context: context,
         finish_reason: reason,
         message: message
       }}
    end)
  end

  defp export(id, n, inputs, name) do
    Enum.each(inputs ++ [nil], &reply/1)

    signal =
      Jido.Signal.new!("jido.ai.request", %{input: "T-1", stream: false}, source: "/fixture")

    assert {:ok,
            %{
              "status" => "completed",
              "output" => "open",
              "turn_id" => turn,
              "session_id" => session
            } = saved} = Jidoka.run(id, signal)

    assert {:ok, %{definition_version: ^n}} = Runtime.agent_status(id)
    assert {:ok, ^saved} = Jidoka.run(id, signal)
    assert {:error, :session_not_found} = Runtime.headless_trace("other", session)
    assert {:ok, %{agent_id: ^id, entries: entries}} = Runtime.headless_trace(id, session)
    items = Enum.filter(entries, &(&1.turn_id == turn))

    calls =
      for e <- items, e.kind == "ai_tool_attempt" do
        Map.merge(
          Map.take(e, [:seq, :name, :status, :duration_ms]),
          Map.take(e.details, [:call_id, :round])
        )
        |> Map.reject(fn {_, v} -> is_nil(v) end)
      end

    IO.inspect(
      {name,
       Enum.map(entries, &{&1.kind, &1.turn_id == turn, &1.status, &1.details[:action_calls]}),
       calls}
    )

    assert length(calls) == length(inputs)

    assert Enum.any?(
             items,
             &(&1.kind == "ai_request_outcome" and &1.details.action_calls == length(calls))
           )

    row = %{
      id: "T-1",
      input: %{task: "Find ticket", user_input: "T-1"},
      expected: %{response: "open", outcome: "open", required_tools: ["lookup"]},
      output: %{response: saved["output"], status: saved["status"], tool_calls: calls},
      metadata: %{
        format_version: 1,
        agent_id: id,
        definition_version: to_string(n),
        session_id: session,
        turn_id: turn,
        trial: 1,
        execution_id: signal.id,
        evidence_complete: true
      }
    }

    File.write!("../" <> name <> ".jsonl", JSON.encode!(row) <> "\n")
    {turn, Enum.map(calls, & &1.status)}
  end

  test "compare saved revisions with pinned versions" do
    start_supervised!(Jidoka.Jido)
    start_supervised!(Runtime.headless_task_child())
    Mimic.set_mimic_global()

    document =
      JidokaTest.DefinitionFixtures.document("ai-session", "Runtime Session", %{
        "id" => "fixture/ai-session",
        "vsn" => 1
      })

    assert {:ok, %{id: id, definition_version: 1}} = Jidoka.create_agent(document)
    {first, []} = export(id, 1, [], "guess")
    {:ok, %{stream_version: version, document: doc}} = Jidoka.Agents.get(id)

    updated =
      put_in(doc, ["definition", "definition", "plugins", Access.at!(0), "data", "tools"], [
        %{"id" => "fixture/session-reply", "vsn" => 1}
      ])

    assert {:ok, %{definition_version: 2}} =
             Jidoka.revise_agent(id, updated, expected_stream_version: version)

    {second, [success]} = export(id, 2, ["T-1"], "verified")
    refute first == second
    {_, [failed]} = export(id, 2, ["missing"], "failed")
    refute failed == success
    {_, [^failed, ^success]} = export(id, 2, ["missing", "T-1"], "retry")
  end
end
```
