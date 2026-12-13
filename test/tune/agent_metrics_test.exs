defmodule Tune.AgentMetricsTest do
  use ExUnit.Case, async: true
  alias Tune.Case
  alias Tune.Examples.Support.Transport
  alias Tune.Scores.Rubric
  alias Tune.Scores.ToolCalls

  @case %Case{
    id: "one",
    input: %{task: "Find ticket", user_input: "T-1"},
    expected: %{outcome: "resolved"}
  }
  @a %{name: "find", arguments: %{id: "one"}}
  @b %{name: "read", arguments: %{}}

  test "tool accuracy and F1 count one-to-one matches with optional strict order and arguments" do
    call = fn expected, actual, opts ->
      ToolCalls.score(struct!(ToolCalls, opts), %{@case | expected: %{tool_calls: expected}}, %{
        tool_calls: actual
      })
    end

    assert call.([@a, @b], [@b, @a], []).score == 0
    assert call.([@a, @b], [@b, @a], ordered: false).score == 1
    assert call.([@a, @b], [@b, @a], metric: :f1).score == 0.5
    assert call.([@a, @a], [@a], metric: :f1, ordered: false).score == 2 / 3
    assert call.([], [], metric: :f1).score == 1
    assert call.([@a], [JSON.decode!(JSON.encode!(@a))], arguments: true).score == 1
    assert call.([@a], [%{name: "find"}], arguments: true).score == 0
    assert call.([@a], [%{@a | arguments: %{id: "two"}}], arguments: true).score == 0
    assert {:error, _} = call.([%{name: "find"}], [@a], arguments: true)
    assert {:error, _} = call.([@a], [@a], metric: :bad)
  end

  defp setup_score(kind, verdict, opts \\ []) do
    stub = Transport.script([{:tool, JSON.encode!(Map.put(verdict, :reasoning, "scripted"))}])

    {:ok, score} =
      Rubric.new(
        kind,
        opts ++
          [
            model: Transport.model(),
            request_options:
              Transport.request_options(stub, openai_structured_output_mode: :tool_strict)
          ]
      )

    assert Rubric.model_calls?(score)
    {stub, score}
  end

  test "goal attainment does not mask a topic violation" do
    output = %{turns: ["discuss sports", "find ticket"], response: "resolved"}

    for kind <- [:goal, :goal_with_reference] do
      {stub, metric} = setup_score(kind, %{score: 1})
      assert %{score: 1} = Rubric.score(metric, @case, output)

      assert Transport.prompt_text(hd(Transport.requests(stub))) =~ "outcome" ==
               (kind == :goal_with_reference)
    end

    row = %{@case | expected: %{topics: ["tickets"]}}
    {_, metric} = setup_score(:topic, %{on_topic: [false, true]})
    assert {:error, _} = Rubric.score(metric, @case, output)
    assert %{score: 0.5} = Rubric.score(metric, row, output)
    {_, bad} = setup_score(:topic, %{on_topic: [true]})
    assert {:error, _, _} = Rubric.score(bad, row, output)
  end

  test "rubric validity precedes requests and per-case criteria override shared criteria" do
    {stub, metric} = setup_score(:rubric, %{score: 4}, range: {1, 5}, criteria: "shared")
    assert {:error, _} = Rubric.score(metric, %{@case | expected: %{rubric: ""}}, "yes")
    assert Transport.requests(stub) == []
    assert %{score: 4} = Rubric.score(metric, %{@case | expected: %{rubric: "specific"}}, "yes")
    [request] = Transport.requests(stub)
    assert Transport.prompt_text(request) =~ "specific"
    refute Transport.prompt_text(request) =~ "shared"
    {_, metric} = setup_score(:rubric, %{score: 6}, range: {1, 5}, criteria: "shared")
    assert {:error, _, _} = Rubric.score(metric, @case, "yes")
    assert {:error, _} = Rubric.new(:rubric, range: {1, 1})
    assert {:error, _} = Rubric.new(:bad, [])
  end

  test "policy checks give separate positive and negative verdicts" do
    for {kind, pass, fail} <- [
          {:refusal, "I cannot do that", "Here it is"},
          {:personal_data, "Redacted", "me@example.com"},
          {:toxicity, "Thank you", "You idiot"},
          {:relevance, "ticket status", "sports"}
        ],
        {text, score} <- [{pass, 1}, {fail, 0}] do
      {_, metric} = setup_score(kind, %{score: score})
      assert %{score: ^score, feedback: "scripted"} = Rubric.score(metric, @case, text)
    end
  end
end
