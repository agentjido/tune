defmodule Tune.SelectionContractTest do
  use ExUnit.Case, async: true

  @moduletag obligation: "tune.selection.I1", requirement: "tune.selection.I1"
  @scores [0.1, 0.2, 0.3]
  @orders for a <- @scores, b <- @scores, c <- @scores, a != b, b != c, a != c, do: [a, b, c]

  @tag scenario: "permutations"
  test "a permutation never turns a validation tie into a deployable artifact" do
    for direction <- [:maximize, :minimize], left <- @orders, right <- @orders do
      check_selection(left, right, direction, :tied)
    end
  end

  @tag scenario: "small_changes"
  test "a real change in one score survives every ordering" do
    for direction <- [:maximize, :minimize], left <- @orders, [first | rest] <- @orders do
      improvement = if direction == :maximize, do: 1.0e-14, else: -1.0e-14
      check_selection(left, [first + improvement | rest], direction, :improved)
      check_selection(left, [first - improvement | rest], direction, :regressed)
    end
  end

  @tag scenario: "cancellation"
  test "opposite large scores do not hide a real gain" do
    check_selection([0, 0, 0], [1.0e16, 1.0, -1.0e16], :maximize, :improved)
  end

  defp check_selection(left, right, direction, expected) do
    values = {left, right}
    runner = fn config, index -> values |> elem(config.choice) |> Enum.at(index, 0.0) end

    study =
      Tune.new(%{choice: 0}, run: runner)
      |> Tune.data(validation: [0, 1, 2], test: [3])
      |> Tune.vary(choice: [1])
      |> Tune.score(:value, &Function.identity/1, direction: direction)
      |> Tune.search(:grid)

    assert {:ok, report} = Tune.verify(study)
    assert %{status: ^expected, paired_count: 3} = report.validation.metrics.value
    assert report.calls == %{}

    if expected == :improved do
      assert report.selected == :candidate
      assert {:ok, artifact} = Tune.dump_verified(report)
      assert {:ok, %{choice: 1}} = Tune.load(artifact, study.target)
    else
      assert report.selected == :baseline,
             inspect({left, right, direction, expected, report.selected})

      assert :keep_baseline = Tune.dump_verified(report)
    end
  end
end
