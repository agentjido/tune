defmodule Tune.ArtifactProvenanceTest do
  use ExUnit.Case, async: true

  alias Tune.Artifact
  alias Tune.Error

  defp study do
    Tune.new(%{x: 0}, run: & &1.x)
    |> Tune.data(validation: [nil])
    |> Tune.vary(x: 0..2)
    |> Tune.score(:accuracy, fn x -> x / 2 end, range: {0, 1})
    |> Tune.score(:cost, &(&1 + 1), range: {0, 5}, direction: :minimize)
    |> Tune.search(:genetic, population_size: 3, generations: 0)
    |> Tune.limit(evaluations: 3)
  end

  defp export(study) do
    assert {:ok, result} = Tune.tune(study)
    assert {:ok, artifact} = Tune.dump(result)
    assert {:ok, json} = Artifact.encode(artifact)
    assert {:ok, decoded} = Artifact.decode(json)
    decoded.provenance
  end

  test "named raw means and settings survive a genetic round trip" do
    provenance = export(Tune.select(study(), :cost))
    assert provenance["best"]["mean"] == 1.0
    assert provenance["best"]["coverage"] == 1.0
    assert provenance["best"]["selected_score"] == -1.0
    assert provenance["settings"]["population_size"] == 3
    refute Map.has_key?(provenance["settings"], "initial_population")
  end

  test "weighted scores expose each raw component independently" do
    best = export(Tune.select(study(), weighted: [cost: 1, accuracy: 2]))["best"]
    assert is_nil(best["mean"])
    assert is_nil(best["coverage"])
    assert best["components"]["cost"]["weight"] == 1
    assert best["components"]["accuracy"]["weight"] == 2
    assert best["components"]["cost"]["coverage"] == 1.0
    assert best["components"]["cost"]["direction"] == "minimize"
    assert is_number(best["components"]["accuracy"]["mean"])
  end

  test "unsafe JSON keys and values return an error before encoding" do
    for params <- [
          %{key: <<255>>},
          %{<<255>> => 1},
          %{key: [%{<<255>> => true}]},
          %{key: %{"v" => <<255>>}},
          %{"key" => 1, key: 2},
          %{{:a, :b} => true}
        ] do
      assert {:error, %Error.Invalid.Option{option: :artifact}} =
               Tune.dump(%Tune.Result{parameters: params, metadata: %{strategy: :grid}})
    end

    assert {:ok, result} = Tune.tune(Tune.select(study(), :accuracy))
    {:ok, artifact} = Tune.dump(result)

    assert {:error, %Error.Invalid.Definition{}} =
             Artifact.encode(put_in(artifact.provenance["source"], <<255>>))
  end

  test "call roles cannot collide or fail during export" do
    for calls <- [%{"judge" => 2, judge: 1}, %{{:judge, 1} => 2}, %{judge: -1}] do
      assert {:ok, result} =
               Tune.replay([%{input: 1, output: 1}])
               |> Tune.score(:custom, fn _ -> %{score: 1, calls: calls} end)
               |> Tune.evaluate()

      assert [%{status: :error, error: %Error.Execution.Callback{}}] = result.observations
      refute result.eligible?

      assert {:error, %Error.Invalid.Definition{}} =
               Tune.dump(%Tune.Result{
                 parameters: %{x: 1},
                 calls: calls,
                 metadata: %{strategy: :grid}
               })
    end

    {:ok, result} = Tune.tune(Tune.select(study(), :cost))
    assert {:ok, artifact} = Tune.dump(%{result | calls: %{judge: 2, target: 1}})
    assert artifact.provenance["calls"] == %{"judge" => 2, "target" => 1}
  end
end
