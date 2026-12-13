defmodule Tune.RetrievalTest do
  use ExUnit.Case, async: true
  alias Tune.Case
  alias Tune.Examples.Support.Transport
  alias Tune.Scores.Claims
  alias Tune.Scores.ContextPrecision
  alias Tune.Scores.Faithfulness
  alias Tune.Scores.Retrieval

  @case %Case{
    id: "held-out",
    input: %{user_input: "Where?", retrieved_contexts: ["wrong"]},
    expected: %{reference: "Paris is in France. It has a river."}
  }
  @out %{response: "Paris is in France", retrieved_contexts: ["Paris, France", "wrong"]}

  defp options(stub),
    do: [
      contexts: :output,
      model: Transport.model(),
      request_options:
        Transport.request_options(stub, openai_structured_output_mode: :tool_strict)
    ]

  test "rank swap on test outputs, no fallback and explicit allowance" do
    stub =
      Transport.respond_with(fn body ->
        relevant = not String.contains?(Transport.prompt_text(body), "wrong")
        {:tool, JSON.encode!(%{relevant: relevant, reasoning: "fixture"})}
      end)

    {:ok, score} = ContextPrecision.new(options(stub))
    {:ok, faith} = Faithfulness.new(options(stub))
    assert {:error, _} = Faithfulness.score(faith, @case, "text")
    assert {:error, _} = ContextPrecision.score(score, @case, %{})
    assert {:error, _} = ContextPrecision.new(contexts: :both)
    assert {:error, _} = Faithfulness.new(123)

    assert {:error, _} =
             ContextPrecision.score(score, %{@case | metadata: %{model_call_allowance: 1}}, @out)

    assert Transport.requests(stub) == []

    for {docs, value} <- [{["wrong", "Paris"], 0.5}, {["Paris", "wrong"], 1.0}] do
      study = Tune.new(docs, run: fn target, _ -> %{retrieved_contexts: target} end)

      {:ok, eval} =
        study |> Tune.data(test: [@case]) |> Tune.score(:precision, score) |> Tune.evaluate()

      assert eval.selected_score == value
      assert eval.calls == %{judge: 2}
    end

    plug =
      Transport.script([
        {:tool, ~s({"statements":[{"text":"Paris"}]})},
        {:tool, ~s({"supported":true,"reasoning":"yes"})}
      ])

    {:ok, metric} = Faithfulness.new(options(plug))

    assert %{score: 1.0} =
             Faithfulness.score(metric, @case, %{@out | retrieved_contexts: ["Paris"]})

    refute inspect(Transport.requests(plug)) =~ "wrong"
  end

  test "ranking is deterministic, duplicates take up space and only the first match counts" do
    row = %{@case | expected: %{relevant_ids: ["a", "b", "b"]}}
    output = %{retrieved_ids: ["x", "b", "b", "a"]}

    for {metric, value} <- [
          precision: 1 / 3,
          recall: 1 / 2,
          reciprocal_rank: 1 / 2,
          ndcg: 1 / (:math.log2(3) + 1)
        ] do
      score = %Retrieval{metric: metric, k: 3}
      assert_in_delta Retrieval.score(score, row, output).score, value, 1.0e-8
      assert Retrieval.score(score, row, %{retrieved_ids: []}).score == 0
      assert {:error, _} = Retrieval.score(score, %{row | expected: %{relevant_ids: []}}, output)
      assert {:error, _} = Retrieval.score(%{score | k: 0}, row, output)
    end
  end

  defp measure(metric, result, output \\ @out) do
    stub = Transport.script([{:tool, JSON.encode!(result)}])
    {:ok, score} = Claims.new(metric, options(stub))
    assert Claims.model_calls?(score)

    assert {:error, _} =
             Claims.score(score, %{@case | metadata: %{model_call_allowance: 0}}, output)

    Claims.score(score, %{@case | metadata: %{model_call_allowance: 1}}, output)
  end

  test "claim and entity recall have independent denominators, reject missing and unbounded checks" do
    assert measure(:context_recall, %{supported: [true, false, true]}).score == 2 / 3
    assert measure(:entity_recall, %{supported: [true, false]}).score == 1 / 2
    assert {:error, _, %{calls: %{judge: 1}}} = measure(:entity_recall, %{supported: []})
    assert {:error, _, _} = measure(:context_recall, %{supported: List.duplicate(true, 65)})

    assert {:error, _} =
             measure(:context_recall, %{}, %{retrieved_contexts: List.duplicate("document", 33)})

    assert {:error, _} = Claims.new(:unsupported, [])
  end

  test "incomplete, extra false and unsupported answers" do
    for {correct, covered, p, r, f} <- [
          {[true], [true, false], 1, 0.5, 2 / 3},
          {[true, true, false], [true, true], 2 / 3, 1, 0.8},
          {[false], [false], 0, 0, 0}
        ] do
      verdict = %{correct: correct, covered: covered}

      for {metric, value} <- [factual_precision: p, factual_recall: r, factual_f1: f] do
        assert_in_delta measure(metric, verdict).score, value, 1.0e-8
      end
    end
  end

  test "a distractor supports a different false claim" do
    decisions = %{
      claims: [
        %{correct: true, relevant: true, irrelevant: false},
        %{correct: false, relevant: true, irrelevant: true},
        %{correct: false, relevant: false, irrelevant: true}
      ]
    }

    output = %{
      response: "Paris is in France. Its river is the Nile. It has a desert.",
      retrieved_contexts: ["Paris, France. River Nile.", "The Nile flows through a desert."]
    }

    assert %{details: %{incorrect_positions: [2]}} = measure(:noise_relevant, decisions, output)
    assert %{details: %{incorrect_positions: [3]}} = measure(:noise_irrelevant, decisions, output)
    assert {:error, _, _} = measure(:noise_relevant, %{claims: []})
  end
end
