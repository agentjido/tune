defmodule Tune.HostGEPATest do
  use ExUnit.Case, async: true

  alias Tune.Examples.Support.Transport

  defp study do
    stub = Transport.respond_with(fn _ -> Transport.chat(new_instruction: "Check the ticket") end)

    proposal = [
      model: Transport.model(),
      adapter: Tune.Adapter.Chat,
      request_options: Transport.request_options(stub)
    ]

    host = fn config, _input ->
      calls =
        if config.rule == "Check the ticket", do: [%{name: "lookup", status: "ok"}], else: []

      %{response: "private answer", tool_calls: calls}
    end

    score = fn row, output ->
      result = Tune.Scores.ToolSuccess.score(%Tune.Scores.ToolSuccess{}, row, output)
      Map.put(result, :feedback, if(result.score == 0, do: "lookup missing", else: "done"))
    end

    row = fn i -> %{input: "private case #{i}", expected: %{required_tools: ["lookup"]}} end

    tune =
      Tune.new(%{rule: "Guess", secret: "private token"}, run: host, proposal: proposal)
      |> Tune.data(train: [row.(1)], validation: [row.(2)], test: [row.(3)])
      |> Tune.score(:success, score)
      |> Tune.score(:other, fn _ -> %{score: 1, feedback: "private reason"} end)
      |> Tune.select(:success)
      |> Tune.search(:gepa, parameter: :rule, objective: "Resolve tickets", max_iterations: 1)
      |> Tune.limit(model_calls: 4, seed: 42)

    {tune, stub}
  end

  test "reflects on approved score feedback only and exports just the named field" do
    {tune, stub} = study()
    assert {:ok, report} = Tune.verify(tune)
    assert report.selected == :candidate
    assert report.validation.metrics.success.delta == 1
    assert report.test.selected_score == 1
    assert report.calls == %{proposal: 1}
    assert [request] = Transport.requests(stub)
    text = Transport.prompt_text(request)
    assert text =~ "lookup missing"
    assert text =~ "Guess"
    refute text =~ "private"
    assert {:ok, artifact} = Tune.dump(report.search)
    assert {:ok, json} = Tune.Artifact.encode(artifact)
    refute json =~ "private"
    assert {:ok, decoded} = Tune.Artifact.decode(json)

    assert {:ok, %{rule: "Check the ticket", secret: "fresh"}} =
             Tune.load(decoded, %{rule: "", secret: "fresh"})

    assert {:ok, comparison} = Tune.compare(tune, decoded, split: :test)
    assert comparison.metrics.success.delta == 1
  end

  test "pause and resume preserve the frontier, budget, history and next training batch" do
    {tune, stub} = study()
    {:gepa, opts} = tune.strategy
    opts = Keyword.put(opts, :max_iterations, 3)
    assert {:ok, full} = Tune.tune(Tune.search(tune, :gepa, opts))
    owner = self()

    pause = fn saved ->
      send(owner, {:saved, saved})
      :halt
    end

    assert {:ok, first} =
             tune |> Tune.search(:gepa, opts ++ [on_checkpoint: pause]) |> Tune.tune()

    assert first.stop_reason == :paused
    refute first.complete?
    assert first.calls == %{proposal: 1}
    assert_received {:saved, %{iteration: 1} = saved}
    refute inspect(saved) =~ "private"
    restart = Tune.search(tune, :gepa, opts ++ [resume: saved])
    assert {:ok, resumed} = Tune.tune(restart)
    assert resumed.complete?
    assert resumed.calls == full.calls
    assert resumed.value == full.value
    assert resumed.metadata.notes == full.metadata.notes
    assert Enum.map(resumed.history, & &1.id) == Enum.map(full.history, & &1.id)
    assert length(Transport.requests(stub)) == 6
    assert {:error, _} = restart |> Tune.data(train: [1]) |> Tune.tune()
    assert {:error, _} = restart |> Tune.limit(seed: 21) |> Tune.tune()
    assert {:error, _} = restart |> Tune.limit(model_calls: 20) |> Tune.tune()
    assert {:error, _} = Tune.tune(%{restart | target: %{rule: "new"}})
    assert {:error, _} = tune |> Tune.search(:gepa, opts ++ [resume: :bad]) |> Tune.tune()
    assert Transport.requests(stub) == []
  end

  test "invalid targets, missing roles, budgets, bad sources and overlap fail before proposals" do
    {tune, stub} = study()

    for invalid <- [
          %{tune | runner: &Function.identity/1},
          %{tune | target: %{}},
          %{tune | target: %{rule: " "}},
          %{tune | models: %{}},
          %{tune | limits: %{}},
          %{tune | cancel: fn -> true end},
          Tune.vary(tune, rule: ["new"]),
          Tune.data(tune, train: fn -> raise "unavailable" end),
          Tune.data(tune, validation: tune.data.train),
          Tune.search(tune, :gepa)
        ] do
      assert {:error, _} = Tune.tune(invalid)
    end

    assert Transport.requests(stub) == []
  end

  test "failed training cannot be sent for reflection and a limited run cannot pass verification" do
    {tune, stub} = study()

    run = fn config, input ->
      if input =~ "case 1", do: {:error, :private}, else: tune.runner.(config, input)
    end

    assert {:ok, result} = Tune.tune(%{tune | runner: run})
    assert result.value == tune.target
    assert {:error, _} = tune |> Tune.limit(evaluations: 1) |> Tune.verify()
    assert Transport.requests(stub) == []
  end
end
