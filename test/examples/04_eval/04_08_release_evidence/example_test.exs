defmodule Tune.Examples.ReleaseEvidenceTest do
  use ExUnit.Case, async: true
  @moduletag :example
  alias Tune.Examples.ReleaseEvidence

  @expected %{"A" => "hold", "B" => "hold", "C" => "accept", "D" => "hold", "E" => "accept"}

  setup_all do
    {:ok, result} = ReleaseEvidence.run()
    %{result: result, rules: ReleaseEvidence.rules()}
  end

  test "green CI alone approves three of five cases that lack valid evidence", %{result: result} do
    green = result.replay.green_ci
    assert green.expected == @expected
    assert green.actual == Map.new(@expected, fn {id, _} -> {id, "accept"} end)
    assert green.false_approvals == ["A", "B", "D"]
    assert green.false_blocks == []
    refute green.passed
  end

  test "the candidate-bound rule matches every expected decision", %{result: result} do
    bound = result.replay.candidate_bound
    assert bound.actual == @expected
    assert bound.correct == 5
    assert bound.false_approvals == [] and bound.false_blocks == []
    assert bound.passed
    assert %{paired: 5, passed: true, regressions: []} = result.paired
    assert result.paired.metrics["false_approval"].mean == -0.6
  end

  test "A to C cannot separate commit binding or retry handling, the frozen hold-out can",
       %{result: result} do
    for rule <- [:candidate_bound, :any_commit, :every_run] do
      assert result.development[rule].correct == 3
    end

    assert result.development.green_ci.false_approvals == ["A", "B"]
    holdout = result.holdout
    assert holdout.candidate_bound.actual == %{"D" => "hold", "E" => "accept"}
    assert holdout.candidate_bound.passed
    assert holdout.any_commit.false_approvals == ["D"]
    assert holdout.every_run.false_blocks == ["E"]
    assert holdout.green_ci.false_approvals == ["D"]
  end

  test "hold-out scoring refuses a rule that differs from the frozen digest", %{rules: rules} do
    assert {:error, :rule_changed} = ReleaseEvidence.run(holdout_rule: rules.any_commit)

    tweaked = %{rules.candidate_bound | check: {:candidate, :all}}
    assert {:error, :rule_changed} = ReleaseEvidence.run(holdout_rule: tweaked)
  end

  test "changing the candidate commit invalidates old independent evidence", %{rules: rules} do
    {:ok, development} = ReleaseEvidence.cases("development")
    {:ok, holdout} = ReleaseEvidence.cases("holdout")
    new = String.duplicate("e", 40)

    for row <- development ++ holdout, row.expected["decision"] == "accept" do
      assert %{decision: "accept"} = ReleaseEvidence.decide(rules.candidate_bound, row.input)
      moved = ReleaseEvidence.retarget(row, new)

      assert %{decision: "hold", reason: "stale_check"} =
               ReleaseEvidence.decide(rules.candidate_bound, moved.input)

      assert %{decision: "accept"} = ReleaseEvidence.decide(rules.green_ci, moved.input)
    end
  end

  test "unsupported or incomplete evidence holds the release", %{rules: rules} do
    {:ok, [_, _, c]} = ReleaseEvidence.cases("development")
    full = c.input["candidate"]
    short = %{"commit" => String.slice(full, 0, 7), "status" => "passed"}
    bound = rules.candidate_bound

    assert %{reason: "stale_check"} =
             ReleaseEvidence.decide(bound, %{c.input | "checks" => [short]})

    failed_ci = c.input["ci"] ++ [%{"commit" => full, "status" => "failed"}]
    assert %{reason: "ci"} = ReleaseEvidence.decide(bound, %{c.input | "ci" => failed_ci})

    assert %{reason: "no_candidate"} =
             ReleaseEvidence.decide(bound, Map.delete(c.input, "candidate"))

    rerun = c.input["checks"] ++ [%{"commit" => full, "status" => "failed"}]

    assert %{reason: "failed_check"} =
             ReleaseEvidence.decide(bound, %{c.input | "checks" => rerun})
  end
end
