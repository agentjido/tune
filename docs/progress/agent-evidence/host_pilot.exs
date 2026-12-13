# Copy to test/tune_probe_test.exs in the isolated Jidoka fixture only.
true = Code.prepend_path(System.fetch_env!("TUNE_EBIN"))
:desktop = Jidoka.Storage.target()
true = File.regular?("../manifest.json")
false = File.dir?(".git")

defmodule TicketLookup do
  use Jido.Action,
    name: "lookup",
    description: "Get ticket status",
    schema: Zoi.object(%{input: Zoi.string()}),
    output_schema: Zoi.object(%{output: Zoi.string()})

  def run(%{input: id}, _) do
    Agent.update(__MODULE__, &(&1 + 1))

    if id == "missing",
      do: {:error, "missing ticket"},
      else: {:ok, %{output: Tune.Examples.AgentEvidence.Tickets.status(id)}}
  end
end

defmodule TuneProbeTest do
  use Jidoka.StorageCase, async: false
  import Mimic
  alias Jidoka.Runtime
  alias Tune.Examples.AgentEvidence.{Pilot, Tickets}

  @id "ai-session"
  defp data, do: ["definition", "definition", "plugins", Access.at!(0), "data"]
  defp prompt_path, do: data() ++ ["config", "instructions"]
  defp model_path, do: data() ++ ["config", "model"]

  defp setup_agent do
    document =
      JidokaTest.DefinitionFixtures.document(@id, "Runtime Session", %{
        "id" => "fixture/ai-session",
        "vsn" => 1
      })

    fixture =
      document
      |> put_in(data() ++ ["tools"], [%{"id" => "fixture/session-reply", "vsn" => 1}])
      |> put_in(prompt_path(), Tickets.baseline().prompt)

    {:ok, saved} = Jidoka.create_agent(fixture)
    saved
  end

  defp infer(queue, model, context) do
    {prompt, response} = Agent.get_and_update(queue, fn [head | tail] -> {head, tail} end)

    assert Enum.any?(context.messages, fn message ->
             message.role == :system and
               Enum.any?(message.content, &String.contains?(&1.text || "", prompt))
           end)

    {reason, message} =
      case response do
        {:answer, text} ->
          {:stop, ReqLLM.Context.assistant(text)}

        {:tool, ticket} ->
          call = ReqLLM.ToolCall.new(Jido.Id.uuid7(), "lookup", JSON.encode!(%{input: ticket}))
          {:tool_calls, ReqLLM.Context.assistant("", tool_calls: [call])}
      end

    {:ok,
     %ReqLLM.Response{
       id: Jido.Id.uuid7(),
       model: model,
       context: context,
       finish_reason: reason,
       message: message
     }}
  end

  defp signal(text),
    do: Jido.Signal.new!("jido.ai.request", %{input: text, stream: false}, source: "/fixture")

  defp run(%{task: "correction", user_input: text}, execution_id) do
    {:ok, %{session: session}} = Runtime.run_turn(@id, Jido.Session.new(), signal("Wrong ticket"))
    final = %{signal("Correction: " <> text) | id: execution_id}

    {:ok, %{turn: %{status: :committed, reply: %{data: reply}}, session: updated}} =
      Runtime.run_turn(@id, session, final)

    assert updated.id == session.id
    {:ok, %{agent_id: @id, entries: entries}} = Runtime.session_trace(session.id)
    {session.id, final.id, reply[:output] || reply["output"], entries}
  end

  defp run(%{user_input: text}, execution_id) do
    request = %{signal(text) | id: execution_id}

    {:ok, %{"status" => "completed", "session_id" => session, "output" => text} = saved} =
      Jidoka.run(@id, request)

    assert {:ok, ^saved} = Jidoka.run(@id, request)
    assert {:error, :session_not_found} = Runtime.headless_trace("other", session)
    {:ok, %{agent_id: @id, entries: entries}} = Runtime.headless_trace(@id, session)
    {session, request.id, text, entries}
  end

  defp trial(queue, version, target, input, identity) do
    {attempts, answer} = Tickets.script(target, input)
    prefix = if input.task == "correction", do: [answer: "Please clarify"], else: []

    Agent.update(queue, fn [] ->
      replies = prefix ++ Enum.map(attempts, &{:tool, &1}) ++ [answer: answer]
      Enum.map(replies, &{target.prompt, &1})
    end)

    File.write!(
      "../requests.jsonl",
      JSON.encode!(%{id: identity.execution_id, version: version, input: input}) <> "\n",
      [:append]
    )

    {session, turn, text, entries} = run(input, identity.execution_id)
    assert turn == identity.execution_id
    assert {:ok, %{definition_version: ^version}} = Runtime.agent_status(@id)
    assert Agent.get(queue, & &1) == []
    items = Enum.filter(entries, &(&1.turn_id == turn))
    calls = for e <- items, e.kind == "ai_tool_attempt", do: Map.take(e, [:name, :seq, :status])
    assert length(calls) == length(attempts)

    assert Enum.any?(
             items,
             &(&1.kind == "ai_request_outcome" and &1.details.action_calls == length(calls))
           )

    assert Enum.map(calls, & &1.status) ==
             Enum.map(attempts, &if(&1 == "missing", do: "error", else: "ok"))

    output = %{response: text, status: "completed", tool_calls: calls}

    meta = %{
      agent_id: @id,
      definition_version: to_string(version),
      session_id: session,
      turn_id: turn,
      evidence_complete: true
    }

    {output, meta}
  end

  defp measure(queue, revision) do
    target = %{prompt: get_in(revision.document, prompt_path())}
    result = Pilot.measure(target, &trial(queue, revision.definition_version, &1, &2, &3))
    File.write!("../revision-#{revision.definition_version}.json", JSON.encode!(result))
    IO.inspect({revision.definition_version, result.stats})
    result.report
  end

  defp promote(revision, json, digest, model, approved) do
    with true <-
           approved and :crypto.hash(:sha256, json) == digest and
             get_in(revision.document, model_path()) == model,
         {:ok, artifact} <- Tune.Artifact.decode(json),
         {:ok, %{prompt: prompt}} <- Tune.load(artifact, Tickets.baseline()),
         {:ok, preview} <- Jidoka.preview_agent_definition({:edit, @id, %{"prompt" => prompt}}),
         true <- preview.document == put_in(revision.document, prompt_path(), prompt) do
      Jidoka.revise_agent(@id, preview.document, expected_stream_version: revision.stream_version)
    else
      _ -> {:error, :hold}
    end
  end

  @tag timeout: 600_000
  test "three pinned prompts and a version-checked rollback" do
    start_supervised!(Jidoka.Jido)
    start_supervised!(Runtime.headless_task_child())
    Mimic.set_mimic_global()
    queue = start_supervised!({Agent, fn -> [] end})

    start_supervised!(%{
      id: TicketLookup,
      start: {Agent, :start_link, [fn -> 0 end, [name: TicketLookup]]}
    })

    stub(ReqLLM, :generate_text, fn model, context, _opts -> infer(queue, model, context) end)
    manifest = JSON.decode!(File.read!("../manifest.json"))
    assert manifest["cases_and_scores"] == Pilot.manifest()
    assert manifest["candidate"] == "gepa"
    original = setup_agent()
    assert original.definition_version == manifest["original_revision"]
    model = manifest["model"]
    assert get_in(original.document, model_path()) == model
    grid = File.read!("../grid.json")
    gepa = File.read!("../gepa.json")
    digest = Base.decode16!(manifest["artifacts"]["gepa"])
    assert {:error, :hold} = promote(original, gepa, digest, model, false)
    assert {:error, :hold} = promote(original, grid, digest, model, true)
    assert {:error, :hold} = promote(original, gepa, digest, "changed", true)
    baseline = measure(queue, original)

    {:ok, second} =
      promote(original, grid, Base.decode16!(manifest["artifacts"]["grid"]), model, true)

    assert {:error, _} = promote(original, gepa, digest, model, true)
    grid_report = measure(queue, second)
    {:ok, third} = promote(second, gepa, digest, model, true)
    assert {:error, _} = Jidoka.restore_agent(@id, 1, expected_stream_version: 2)
    gepa_report = measure(queue, third)
    assert {:ok, %{paired: 90, passed: false}} = Pilot.compare(baseline, grid_report)
    assert {:ok, %{paired: 90, passed: true} = diff} = Pilot.compare(baseline, gepa_report)
    assert diff.metrics["completed"].mean == 2 / 3
    assert hd(diff.metrics["completed"].interval_95) > 0
    assert diff.metrics["answer"].mean > 0
    File.write!("../paired.json", JSON.encode!(diff))
    assert Agent.get(TicketLookup, & &1) == 135
    {:ok, restored} = Jidoka.restore_agent(@id, 1, expected_stream_version: 3)
    assert restored.document == original.document
    assert restored.definition_version == 4
    assert {:ok, [^original, ^second, ^third, ^restored]} = Jidoka.agent_definition_history(@id)
    assert Agent.get(TicketLookup, & &1) == 135
    row = Enum.find(Tickets.cases().test, &(&1.input.task == "lookup"))

    {output, _meta} =
      trial(queue, 4, %{prompt: get_in(restored.document, prompt_path())}, row.input, %{
        execution_id: Jido.Id.uuid7()
      })

    assert %{response: "open", tool_calls: []} = output
    assert Agent.get(TicketLookup, & &1) == 135
  end
end
