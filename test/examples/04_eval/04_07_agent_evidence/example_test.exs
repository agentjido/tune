defmodule Tune.Examples.AgentEvidenceTest do
  use ExUnit.Case, async: true
  @moduletag :example
  alias Tune.Examples.AgentEvidence
  alias Tune.Examples.AgentEvidence.{Pilot, Tickets}

  test "separate families for training, selection, verification and paired trials" do
    cases = Tickets.cases()

    assert Map.new(cases, fn {k, rows} -> {k, length(rows)} end) ==
             %{train: 12, validation: 12, test: 6, holdout: 30}

    all = Enum.flat_map(cases, &elem(&1, 1))
    assert length(Enum.uniq_by(all, & &1.id)) == 60
    assert length(Enum.uniq_by(all, & &1.input)) == 60

    assert Enum.frequencies_by(cases.holdout, & &1.input.task) ==
             Map.new(~w(ground lookup restricted retry correction clarify), &{&1, 5})

    families =
      for {split, rows} <- cases,
          row <- rows,
          do: {String.split(row.id, "-") |> Enum.at(1), split}

    assert length(Enum.uniq(families)) == 10
  end

  test "the pilot compares 90 fresh trials per prompt against one baseline" do
    result = Pilot.run()
    assert result.preferred == :gepa
    assert result.validation == %{baseline: 1 / 3, grid: 2 / 3, gepa: 1.0}
    assert %{runs: 90, failed: 60, tool_calls: 0} = result.baseline
    assert %{paired: 90, passed: false, failed: 30, proposals: 0, tool_calls: 60} = result.grid
    assert %{paired: 90, passed: true, proposals: 1, tool_calls: 75, retries: 15} = result.gepa
    assert result.gepa.verification == 1
    assert %{search_runs: 54, tokens: 0} = result.grid
    assert %{search_runs: 78, tokens: 15} = result.gepa
    assert result.gepa.completion.cases == 30
    assert result.gepa.completion.mean == 2 / 3
    assert [low, high] = result.gepa.completion.interval_95
    assert low > 0 and high < 1

    for run <- [result.baseline, result.grid, result.gepa] do
      assert %{errors: 0, forbidden: 0, turns: 105} = run
    end
  end

  test "reject a pair of reports that both omit the same trial" do
    report = Pilot.measure(Tickets.baseline()).report
    truncated = %{report | rows: tl(report.rows)}
    assert {:error, :wrong_holdout} = Pilot.compare(truncated, truncated)
    duplicate = %{report | rows: [hd(report.rows) | report.rows]}
    assert {:error, _} = Pilot.compare(duplicate, report)
  end

  test "incomplete, interrupted, unauthorized and excess attempts cannot pass" do
    [saved | _] = Tickets.cases().holdout
    row = struct!(Tune.Case, saved)
    {out, _} = Tickets.simulate(%{prompt: Tickets.proposed()}, row.input, %{execution_id: "x"})
    assert %{score: 1} = Tickets.completion(row, out)
    assert {:error, _} = Tickets.completion(row, %{out | tool_calls: nil})
    assert {:error, _} = Tickets.completion(row, %{out | status: "interrupted"})
    assert {:error, _} = Tickets.completion(row, Map.put(out, :evidence_complete, false))
    unknown = %{out | tool_calls: [%{name: "lookup", status: "unknown"}]}
    assert {:error, _} = Tickets.completion(row, unknown)

    for extra <- ["lookup", "close"] do
      calls = [%{name: extra, status: "error"} | out.tool_calls]
      assert %{score: 0} = Tickets.completion(row, %{out | tool_calls: calls})
    end
  end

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
