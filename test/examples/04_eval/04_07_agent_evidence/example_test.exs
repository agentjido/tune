defmodule Tune.Examples.AgentEvidenceTest do
  use ExUnit.Case, async: true
  @moduletag :example
  alias Tune.Examples.AgentEvidence

  test "the offline benchmark reports all host executions, proposals and paired test scores" do
    assert [grid, gepa] = AgentEvidence.benchmark()
    assert %{strategy: :grid, target_runs: 14, proposals: 0} = grid
    assert %{strategy: :gepa, target_runs: 18, proposals: 1} = gepa

    for row <- [grid, gepa] do
      assert row.candidates == 2
      assert row.paired == 2
      assert row.test_score == 1
      assert row.answer_delta == 0
      assert row.completion_delta == 1
    end
  end

  test "replay scores both revisions without a target" do
    {:ok, report} = AgentEvidence.replay()
    assert report.guess.totals.calls == %{}
    assert report.verified.totals.calls == %{}
    assert report.forward.passed
    assert report.forward.metrics["answer"].mean == 0
    assert report.forward.metrics["completed"].mean == 1
    refute report.reverse.passed
    assert report.reverse.metrics["completed"].mean == -1
    refute report.deleted.passed
    assert report.deleted.incomplete == 1
  end

  test "selection sees validation only and the artifact reloads without the training data" do
    owner = self()

    runner = fn target, input ->
      send(owner, {target.policy, input.ticket})
      AgentEvidence.host(target, input)
    end

    {:ok, result} = AgentEvidence.run(runner: runner)
    assert result.decision == :recommend
    assert result.comparison.case_ids == ["test-1", "test-2"]
    assert result.winner.value == result.restored
    assert result.restored == %{policy: "lookup"}
    assert result.rollback == %{policy: "guess"}
    for id <- ~w(train-1 train-2), do: assert_received({"guess", ^id})

    for id <- ~w(val-1 val-2 test-1 test-2),
        policy <- ~w(guess lookup),
        do: assert_received({^policy, ^id})

    refute_received {_, _}
    refute result.artifact =~ "train-1"
    refute result.artifact =~ "tool_calls"
  end

  test "hold a partial search, missing evidence, or over-budget tool use" do
    assert {:ok, %{decision: :hold, winner: %{complete?: false}}} =
             AgentEvidence.run(evaluations: 1)

    assert {:ok, %{decision: :hold}} = AgentEvidence.run(max_cost: 0)

    runner = fn target, input ->
      output = AgentEvidence.host(target, input)
      if input.ticket == "test-2", do: Map.delete(output, :tool_calls), else: output
    end

    assert {:ok, %{decision: :hold}} = AgentEvidence.run(runner: runner)
  end
end
