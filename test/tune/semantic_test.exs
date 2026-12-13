defmodule Tune.SemanticTest do
  use ExUnit.Case, async: true
  alias Tune.Case
  alias Tune.Examples.Support.Transport
  alias Tune.Scores.Semantic
  @case %Case{id: "held", input: "Question?", expected: "Reference"}

  defp embed(vectors) do
    data =
      for {v, i} <- Enum.with_index(vectors), do: %{index: i, embedding: v, object: "embedding"}

    response = %{
      object: "list",
      model: "text-embedding-3-small",
      data: data,
      usage: %{prompt_tokens: 4, total_tokens: 4}
    }

    stub = Transport.script([{:http_error, 200, response}])

    [
      model: "openai:text-embedding-3-small",
      request_options: Keyword.delete(Transport.request_options(stub), :max_retries)
    ]
  end

  test "cosine range, bad dimensions, zero norm and incorrect batch size" do
    for {v, expected} <- [{[0, 1], 0}, {[-1, 0], -1}, {[1, 1], 1 / :math.sqrt(2)}] do
      {:ok, score} = Semantic.new(:similarity, embedding: embed([[1, 0], v]))
      result = Semantic.score(score, @case, "answer")
      assert %{calls: %{embedding: 1}} = result
      assert_in_delta result.score, expected, 1.0e-8
    end

    for vs <- [[[1, 0], [0, 0]], [[1], [1, 1]], [[1]]] do
      {:ok, score} = Semantic.new(:similarity, embedding: embed(vs))
      assert {:error, _, %{calls: %{embedding: 1}}} = Semantic.score(score, @case, "answer")
    end
  end

  test "relevancy preserves generation evidence when the embedding is over budget" do
    for n <- [2, 5], budget <- 1..2 do
      questions = List.duplicate("a?", n)
      vectors = [[1, 0], [0, 1]] ++ List.duplicate([1, 0], n - 1)
      stub = Transport.script([{:tool, JSON.encode!(%{questions: questions})}])

      judge = [
        model: Transport.model(),
        request_options:
          Transport.request_options(stub, openai_structured_output_mode: :tool_strict)
      ]

      {:ok, metric} =
        Semantic.new(:relevancy, embedding: embed(vectors), judge: judge, questions: n)

      assert Semantic.model_calls?(metric)

      {:ok, report} =
        Tune.replay([%{input: "a?", output: "a"}])
        |> Tune.score(:r, metric)
        |> Tune.limit(model_calls: budget)
        |> Tune.evaluate()

      if budget == 2 do
        assert report.calls == %{embedding: 1, judge: 1}
        assert report.selected_score == (n - 1) / n
      else
        assert report.calls == %{judge: 1}
        refute report.eligible?
      end
    end
  end

  test "invalid questions and embedding errors retain charges" do
    stub =
      Transport.script([
        {:tool, ~s({"questions":[]})},
        {:http_error, 422, %{"error" => %{"message" => "bad reply"}}}
      ])

    judge = [
      model: Transport.model(),
      request_options:
        Transport.request_options(stub, openai_structured_output_mode: :tool_strict)
    ]

    assert {:error, _} = Semantic.new(:foo, [])

    assert {:error, _} =
             Semantic.new(:relevancy, embedding: embed([]), judge: judge, questions: 6)

    {:ok, metric} = Semantic.new(:relevancy, embedding: embed([]), judge: judge)

    for _ <- 1..2,
        do: assert({:error, _, %{calls: %{judge: 1}}} = Semantic.score(metric, @case, "a"))

    error = Transport.script([{:http_error, 422, %{"error" => %{"message" => "bad vector"}}}])

    {:ok, bad} =
      Semantic.new(:similarity,
        embedding: [
          model: "openai:text-embedding-3-small",
          request_options: Keyword.delete(Transport.request_options(error), :max_retries)
        ]
      )

    assert {:error, _, %{calls: %{embedding: 1}}} = Semantic.score(bad, @case, "a")
  end
end
