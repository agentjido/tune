defmodule Tune.JudgeScoresTest do
  use ExUnit.Case, async: true

  alias Tune.Case
  alias Tune.Examples.Support.Transport
  alias Tune.Scores.ContextPrecision
  alias Tune.Scores.Faithfulness

  defp judge_options(stub) do
    [
      model: Transport.model(),
      request_options:
        Transport.request_options(stub,
          openai_structured_output_mode: :tool_strict
        )
    ]
  end

  test "faithfulness uses structured ReqLLM calls and keeps judge evidence" do
    stub =
      Transport.script([
        {:tool, ~s({"statements":[{"text":"Paris is in France."}]})},
        {:tool, ~s({"supported":true,"reasoning":"The context states it."})}
      ])

    {:ok, score} = Faithfulness.new(judge_options(stub))

    tune_case = %Case{
      id: "faithful",
      input: %{retrieved_contexts: ["Paris is the capital of France."]},
      expected: nil
    }

    assert {:ok, evaluation} =
             Tune.new(%{}, run: fn _target, _input -> %{response: "Paris is in France."} end)
             |> Tune.data(test: [tune_case])
             |> Tune.score(:faithfulness, score, range: {0.0, 1.0})
             |> Tune.evaluate()

    assert evaluation.selected_score == 1.0
    assert evaluation.calls == %{judge: 2}
    [observation] = evaluation.observations
    assert observation.feedback.faithfulness == "1/1 statements supported"
    assert length(observation.metadata.scores.faithfulness.judge_calls) == 2
    assert length(Transport.requests(stub)) == 2
  end

  test "context precision preserves retrieval order" do
    stub =
      Transport.respond_with(fn body ->
        prompt = Transport.prompt_text(body)
        relevant = not String.contains?(prompt, "irrelevant")
        {:tool, JSON.encode!(%{relevant: relevant, reasoning: "scripted"})}
      end)

    {:ok, score} = ContextPrecision.new(judge_options(stub))

    tune_case = %Case{
      id: "precision",
      input: %{
        user_input: "Where is Paris?",
        retrieved_contexts: ["irrelevant", "Paris is in France", "France contains Paris"]
      },
      expected: "Paris is in France"
    }

    assert {:ok, evaluation} =
             Tune.new(%{}, run: fn _target, _input -> :unused end)
             |> Tune.data(test: [tune_case])
             |> Tune.score(:context_precision, score, range: {0.0, 1.0})
             |> Tune.evaluate()

    assert_in_delta evaluation.selected_score, 0.5833, 0.001
    [observation] = evaluation.observations

    assert Enum.map(observation.metadata.scores.context_precision.details.contexts, & &1.relevant) ==
             [false, true, true]

    assert evaluation.calls == %{judge: 3}
  end

  test "generic search with a judge requires a model call limit" do
    stub = Transport.script([])
    {:ok, score} = Faithfulness.new(judge_options(stub))

    tune_case = %Case{
      id: "limit",
      input: %{retrieved_contexts: ["context"]},
      expected: nil
    }

    pipeline =
      Tune.new(%{value: 0}, run: fn _target, _input -> %{response: "answer"} end)
      |> Tune.data(validation: [tune_case])
      |> Tune.vary(value: 0..1)
      |> Tune.score(:faithfulness, score, range: {0.0, 1.0})
      |> Tune.search(:genetic, population_size: 2, generations: 0)
      |> Tune.limit(evaluations: 2)

    assert {:error, %Tune.Error.Invalid.Option{option: :model_calls}} = Tune.tune(pipeline)
    assert Transport.requests(stub) == []
  end

  test "malformed retrieval evidence cannot consume an unrecorded judge call" do
    stub = Transport.respond_with(fn _ -> {:tool, ~s({"statements":[]})} end)
    {:ok, faith} = Faithfulness.new(judge_options(stub))
    {:ok, precision} = ContextPrecision.new(judge_options(stub))

    for metric <- [faith, precision], bad <- [%{"text" => "Paris"}, "", <<255>>, nil] do
      row = %{
        input: %{retrieved_contexts: ["France", bad], user_input: "Where?"},
        expected: "Paris",
        output: "France"
      }

      assert {:ok, result} =
               List.duplicate(row, 4)
               |> Tune.replay()
               |> Tune.score(:quality, metric)
               |> Tune.limit(model_calls: 2)
               |> Tune.evaluate()

      assert result.calls == %{}
      assert length(result.observations) == 4
      assert Enum.all?(result.observations, &match?(%Tune.Error.Invalid.Input{}, &1.error))
      assert Transport.requests(stub) == []
    end
  end

  test "a failed or unaffordable support check preserves the extraction call" do
    for cap <- [1, 2] do
      stub =
        Transport.script([
          {:tool, ~s({"statements":[]})},
          {:http_error, 422, %{"error" => %{"message" => "bad reply"}}}
        ])

      {:ok, score} = Faithfulness.new(judge_options(stub))

      assert {:ok, result} =
               Tune.replay([%{input: %{retrieved_contexts: ["Paris"]}, output: "France"}])
               |> Tune.score(:quality, score)
               |> Tune.limit(model_calls: cap)
               |> Tune.evaluate()

      assert result.calls == %{judge: cap}
      assert length(Transport.requests(stub)) == cap
      assert [%{score_errors: %{quality: _}}] = result.observations
      refute result.eligible?
    end
  end

  test "a global shortage cannot award a winner through the failure penalty" do
    for cap <- 1..4, extra <- [[], [row_calls: 3, concurrency: 2]] do
      stub = Transport.respond_with(fn _ -> {:tool, ~s({"relevant":true,"reasoning":"yes"})} end)
      {:ok, score} = ContextPrecision.new(judge_options(stub))

      row = %{
        input: %{user_input: "Where?", retrieved_contexts: ["Paris", "France"]},
        expected: "Paris"
      }

      outcome =
        Tune.new(%{n: 0}, run: fn _, _ -> "answer" end)
        |> Tune.data(validation: [row])
        |> Tune.score(:quality, score, failure_score: 0)
        |> Tune.vary(n: 1..2)
        |> Tune.search(:grid)
        |> Tune.limit([model_calls: cap, evaluations: 2] ++ extra)
        |> Tune.tune()

      result =
        case outcome do
          {:error, %{report: report}} when cap == 1 -> report
          {:ok, result} when cap > 1 -> result
        end

      assert result.complete? == (cap == 4)
      assert Enum.count(result.history, & &1.evaluation.eligible?) == div(cap, 2)
      assert is_nil(result.best) == (cap == 1)
      assert Map.get(result.calls, :judge, 0) == 2 * div(cap, 2)
      assert length(Transport.requests(stub)) == 2 * div(cap, 2)
    end
  end

  test "a full per-row allowance can still produce an explicit penalty" do
    stub = Transport.script([])
    {:ok, score} = ContextPrecision.new(judge_options(stub))

    row = %{
      input: %{user_input: "Where?", retrieved_contexts: ["Paris", "France"]},
      expected: "Paris",
      output: "Paris"
    }

    assert {:ok, result} =
             Tune.replay([row])
             |> Tune.score(:quality, score, failure_score: 0)
             |> Tune.limit(model_calls: 2, row_calls: 1)
             |> Tune.evaluate()

    assert result.complete? and result.eligible?
    assert result.selected_score == 0
    assert Transport.requests(stub) == []
  end

  defmodule BrokenJudge do
    @behaviour Tune.Score
    defstruct [:owner]

    @impl true
    def model_calls?(_), do: true

    @impl true
    def score(%{owner: owner}, row, _) do
      send(owner, {:dispatched, row.id})
      raise "lost evidence"
    end
  end

  test "lost evidence from a model score reserves the remaining allowance and stops" do
    judge = %BrokenJudge{owner: self()}
    rows = for id <- ["a", "b"], do: %{id: id, input: "question", output: "answer"}

    assert {:ok, result} =
             Tune.replay(rows)
             |> Tune.score(:first, judge, failure_score: 0)
             |> Tune.score(:second, judge)
             |> Tune.limit(model_calls: 3)
             |> Tune.evaluate()

    assert result.stop_reason == :lost_accounting
    assert result.calls == %{judge: 3}
    assert hd(result.observations).metadata.calls_upper_bound?
    refute result.eligible?
    assert_received {:dispatched, "a"}
    refute_received {:dispatched, _}
  end
end
