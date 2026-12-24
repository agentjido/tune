defmodule Tune.Contracts.ReplayContractTest do
  use ExUnit.Case, async: true

  @tag obligation: "tune.replay.I1", requirement: "tune.replay.I1"
  test "replays input and output directly with two independent metrics and no target calls" do
    study =
      [%{"id" => "saved", "input" => "question", "output" => "answer", "expected" => "answer"}]
      |> Tune.replay()
      |> Tune.score(:exact, fn row, output ->
        if row.input == "question" and row.expected == output, do: 1, else: 0
      end)
      |> Tune.score(:broken, fn _row, _output -> {:error, :failed_metric} end)
      |> Tune.limit(model_calls: 0)

    assert {:ok, report} = Tune.evaluate(study)
    assert map_size(report.calls) == 0
    assert report.selected_score == nil
    assert report.summaries.exact.mean == 1
    assert report.summaries.broken.count == 0

    assert [%{id: "saved", scores: %{exact: 1}, score_errors: %{broken: :failed_metric}}] =
             report.observations
  end
end
