defmodule Tune.Examples.PairedReleaseTest do
  use ExUnit.Case, async: true

  @moduletag :example

  alias Tune.Examples.ReleaseGate

  defp corrected(%{policy: :challenger}, :critical), do: "risk-review"
  defp corrected(config, row), do: ReleaseGate.route(config, row)

  test "reject a critical regression despite an improved mean and compare the same ordered cases" do
    assert {:ok, %{decision: :hold_critical_regression, comparison: paired}} = ReleaseGate.run()
    ids = ["critical", "standard", "overflow"]
    assert paired.case_ids == ids
    assert Enum.map(paired.baseline.observations, & &1.id) == ids
    assert Enum.map(paired.challenger.observations, & &1.id) == ids
    assert paired.metrics.route.delta > 0
    assert paired.metrics.route.paired_count == 3
    assert paired.rows["critical"].metrics.route.status == :regressed
  end

  test "hold when a critical score fails even if the other cases improve" do
    for failing_policy <- [:baseline, :challenger] do
      runner = fn
        %{policy: ^failing_policy}, :critical -> {:error, :unavailable}
        config, row -> ReleaseGate.route(config, row)
      end

      assert {:ok, %{decision: :hold_missing_critical_evidence, comparison: paired}} =
               ReleaseGate.run(runner: runner)

      assert paired.complete?
      assert paired.metrics.route.delta == 1.0
      assert paired.metrics.route.paired_count == 2
      assert paired.rows["critical"].metrics.route.status == :error
    end
  end

  test "require the critical row even when every supplied case has paired scores" do
    [_critical | holdout] = ReleaseGate.holdout()

    assert {:ok, %{decision: :hold_missing_critical_evidence, comparison: paired}} =
             ReleaseGate.run(holdout: holdout)

    assert paired.metrics.route.paired_count == length(paired.case_ids)
  end

  test "promote a winner that improves the mean and keeps the critical route correct" do
    assert {:ok, %{decision: :promote, comparison: paired}} =
             ReleaseGate.run(runner: &corrected/2)

    assert paired.rows["critical"].metrics.route.status == :tied
  end

  test "correct critical answers alone cannot promote a tie" do
    runner = fn _, row -> ReleaseGate.route(%{policy: :baseline}, row) end
    assert {:ok, %{decision: :hold, comparison: paired}} = ReleaseGate.run(runner: runner)
    assert paired.rows["critical"].metrics.route.challenger == 1
    assert paired.metrics.route.delta == 0
  end

  test "a tie on two wrong critical answers cannot authorize a release" do
    runner = fn
      _, :critical -> "general"
      config, row -> ReleaseGate.route(config, row)
    end

    assert {:ok, %{decision: :hold, comparison: comparison}} = ReleaseGate.run(runner: runner)
    assert comparison.metrics.route.status == :improved
    assert comparison.rows["critical"].metrics.route.status == :tied
  end

  test "require every planned score pair even when the critical answer is correct" do
    for policy <- [:baseline, :challenger] do
      runner = fn
        %{policy: ^policy}, :overflow -> {:error, :unavailable}
        config, row -> corrected(config, row)
      end

      assert {:ok, %{decision: :hold_incomplete, comparison: comparison}} =
               ReleaseGate.run(runner: runner)

      assert comparison.complete?
      assert comparison.metrics.route.paired_count == 2
      assert comparison.metrics.route.status == :improved
    end

    changed = List.update_at(ReleaseGate.holdout(), -1, &%{&1 | id: "substitute"})

    assert {:ok, %{decision: :hold_incomplete, comparison: swapped}} =
             ReleaseGate.run(runner: &corrected/2, holdout: changed)

    assert swapped.metrics.route.paired_count == 3
  end

  if Tune.Examples.Support.PairedEvidence.plumbline?() do
    alias Plumbline.Assessment

    test "the assessment shows the critical gap and clears it only on a fresh comparison" do
      {:ok, %{assessment: before}} = ReleaseGate.run()
      refute Assessment.passed?(before)
      assert [%{id: "release.critical", status: :drift, actual: 0}] = Assessment.climb(before)

      {:ok, %{assessment: after_fix, decision: :promote}} = ReleaseGate.run(runner: &corrected/2)
      assert Assessment.passed?(after_fix)
      assert Assessment.climb(after_fix) == []
    end

    test "missing and failed observations remain distinct and partial means are unknown" do
      runner = fn
        %{policy: :baseline}, :critical -> {:error, :unavailable}
        config, row -> ReleaseGate.route(config, row)
      end

      {:ok, %{assessment: missing}} = ReleaseGate.run(holdout: tl(ReleaseGate.holdout()))
      {:ok, %{assessment: failed}} = ReleaseGate.run(runner: runner)
      assert missing.errors == %{}
      assert map_size(failed.errors) == 1

      for {report, reason} <- [{missing, :missing_evidence}, {failed, :collection_error}] do
        assert [%{id: "release.critical", status: :unknown, reason: ^reason} | _] =
                 Assessment.climb(report)

        assert Enum.any?(report.results, &(&1.id == "release.accuracy" and &1.status == :unknown))
        refute Assessment.passed?(report)
      end
    end
  end

  test "duplicate IDs and expired deadlines prevent holdout evaluation" do
    target = fn _, _ -> flunk("holdout runner started") end
    [row | _] = ReleaseGate.holdout()

    assert {:error, %Tune.Error.Invalid.Definition{}} =
             ReleaseGate.run(holdout: [row, row], runner: target)

    assert {:ok, %{decision: :hold_incomplete, comparison: %{case_ids: []}}} =
             ReleaseGate.run(
               holdout: fn -> flunk("read expired data") end,
               deadline: 0,
               runner: target
             )
  end

  test "lost baseline call accounting prevents challenger execution" do
    owner = self()

    runner = fn
      %{policy: :baseline}, :standard ->
        receive do
          :release -> "billing"
        after
          2_000 -> raise "timed out without worker cleanup"
        end

      %{policy: :challenger}, row ->
        send(owner, :challenger_started)
        ReleaseGate.route(%{policy: :challenger}, row)

      config, row ->
        ReleaseGate.route(config, row)
    end

    assert {:ok, %{decision: :hold_incomplete, comparison: paired}} =
             ReleaseGate.run(runner: runner, model_calls: 5, row_calls: 1, row_timeout: 200)

    assert paired.baseline.stop_reason == :lost_accounting
    assert paired.challenger.stop_reason == :lost_accounting
    assert paired.rows["critical"].baseline.status == :ok
    refute_received :challenger_started
  end
end
