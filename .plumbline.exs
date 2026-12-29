defmodule Tune.Checks.VerifiedExport do
  @moduledoc false
  @behaviour Plumbline.Plugin

  alias Plumbline.{Check, Command}

  # Run the public API in the production build without any test helpers.
  # Each validation column has a unique best candidate. The test input
  # deliberately changes which choice gets the highest score on that split.
  @script """
  for workers <- [1, 4],
      candidates <- [[1, 2], [2, 1]],
      direction <- [:minimize, :maximize],
      baseline <- [0, 1, 2, 3, 4],
      held_out <- [-1, 1] do
    values = {baseline, 1, 3}
    winner = if direction == :maximize, do: 2, else: 1
    best = elem(values, winner)
    better = if direction == :maximize, do: best > baseline, else: best < baseline
    expected = if better, do: winner, else: 0

    run = fn
      %{choice: choice}, :test -> held_out * choice
      %{choice: choice}, row -> elem(values, choice) + row
    end

    study =
      Tune.new(%{choice: 0, host: "original-host"}, run: run)
      |> Tune.data(validation: [-1, 0, 1], test: [:test])
      |> Tune.vary(choice: candidates)
      |> Tune.score(:quality, &Function.identity/1, direction: direction)
      |> Tune.limit(concurrency: workers)
      |> Tune.search(:grid)

    {:ok, report} = Tune.verify(study)
    %{choice: ^winner} = report.search.value
    %{choice: ^expected} = report.value
    true = report.test.summaries.quality.mean == held_out * expected
    true = report.calls == %{}

    if better do
      {:ok, artifact} = Tune.dump_verified(report)
      {:ok, json} = Tune.Artifact.encode(artifact)
      false = String.contains?(json, "original-host")
      {:ok, decoded} = Tune.Artifact.decode(json)

      {:ok, %{choice: ^winner, host: "new-host"}} =
        Tune.load(decoded, %{choice: 0, host: "new-host"})
    else
      :keep_baseline = Tune.dump_verified(report)
    end
  end

  IO.puts("Verified 80 offline selection and export cases.")
  """

  @impl true
  def check, do: Check.new!(:required, "verified_export", equals: 0)

  @impl true
  def command, do: Command.mix(["run", "--no-start", "-e", @script], :prod)
end

[
  {:jido, coverage: 93},
  :plumbline_credo,
  :ex_dna,
  {:inventory, only: [:load, :bench]},
  {:behavior, requirements: ["tune.replay.I1", "tune.program.I1", "tune.selection.I1"]},
  {:test_suite,
   selection: [
     file: "test/plumbline/behavior/selection_test.exs",
     scenarios: %{"permutations" => 1, "small_changes" => 1, "cancellation" => 1}
   ]},
  Tune.Checks.VerifiedExport
]
