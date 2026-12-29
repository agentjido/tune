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
    assert report.verified.passed
    refute report.guess.passed
    assert report.forward.passed
    assert report.forward.metrics["answer"].mean == 0
    assert report.forward.metrics["completed"].mean == 1
    assert report.forward.metrics["attempts"].mean == 0.25
    assert report.forward.metrics["attempts"].interval_95 == nil
    refute report.reverse.passed
    assert [_, _] = report.reverse.regressions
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

  test "a single wrong answer or costly lookup blocks the candidate, even when averages look good" do
    for change <- [%{response: "closed"}, %{cost: 2}] do
      runner = fn target, input ->
        output = AgentEvidence.host(target, input)

        case {target.policy, input.ticket} do
          {"lookup", "test-1"} -> Map.put(output, :cost, 0)
          {"lookup", "test-2"} -> Map.merge(output, change)
          _ -> output
        end
      end

      assert {:ok, %{decision: :hold, comparison: test}} = AgentEvidence.run(runner: runner)
      assert test.metrics.lookup.status == :improved
      assert test.metrics.cost.challenger_mean <= 1
    end
  end

  if Tune.Examples.Support.PairedEvidence.plumbline?() do
    alias Plumbline.Assessment

    test "policy checks retain ticket identity and interrupted searches cannot pass" do
      assert {:ok, %{assessment: ok, decision: :recommend}} = AgentEvidence.run()
      assert Assessment.passed?(ok)

      {:ok, %{assessment: limited, decision: :hold}} = AgentEvidence.run(max_cost: 0)

      assert Enum.map(Assessment.climb(limited), &{&1.id, &1.gap}) ==
               [{"agent.test-1.cost", 1}, {"agent.test-2.cost", 1}]

      {:ok, %{assessment: partial, decision: :hold}} = AgentEvidence.run(evaluations: 1)
      assert Enum.any?(Assessment.climb(partial), &(&1.id == "agent.search"))
    end

    test "the same 90 trials can meet the quality target and exceed the tool budget" do
      result = Pilot.run()
      report = Pilot.assess(result.gepa, 60)
      assert [%{id: "pilot.calls", actual: 75, gap: 15}] = Assessment.climb(report)
      refute Assessment.passed?(report)
      assert Assessment.passed?(Pilot.assess(result.gepa, 75))
      refute Assessment.passed?(Pilot.assess(result.grid, 75))
      refute Assessment.passed?(Pilot.assess(%{result.gepa | forbidden: 1}, 75))
      refute Assessment.passed?(Pilot.assess(%{result.gepa | paired: 89}, 75))
      refute Assessment.passed?(Pilot.assess(%{result.gepa | errors: 1}, 75))
    end

    test "a failed lookup score identifies the ticket and blocks use of a partial mean" do
      runner = fn target, input ->
        output = AgentEvidence.host(target, input)

        if target.policy == "lookup" and input.ticket == "test-2",
          do: Map.delete(output, :tool_calls),
          else: output
      end

      {:ok, %{assessment: report, decision: :hold}} = AgentEvidence.run(runner: runner)
      assert report.errors == %{"test-2.lookup" => :score_failed}
      gaps = Map.new(Assessment.climb(report), &{&1.id, &1})
      assert gaps["agent.test-2.lookup"].reason == :collection_error
      assert gaps["agent.improvement"].reason == :incomplete_evidence
      assert gaps["agent.improvement"].evidence.paired.lookup == 1
    end
  end
end
