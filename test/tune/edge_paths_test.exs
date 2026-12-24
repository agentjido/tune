defmodule Tune.EdgePathsTest do
  use ExUnit.Case, async: true
  alias Tune.Error
  alias Tune.Examples.Support.Transport
  alias Tune.Predictor
  alias Tune.Result

  @row %{id: "stable", input: 1, output: 2, expected: 2, metadata: %{}}

  def score(row, value), do: {:ok, if(row.expected == value, do: 1, else: 0)}

  test "replay supports saved maps, stable IDs and lazy factories, rejects tuning" do
    {:ok, saved} = Tune.Replay.parse(@row)
    assert Tune.Replay.to_map(saved) == @row
    assert {:error, _} = Tune.Replay.output(%Tune.Case{id: "x", input: 1})

    study =
      Tune.replay(fn -> [saved, %{id: "missing", input: "x"}, %{@row | id: %{}}, :invalid] end)
      |> Tune.score(:check, __MODULE__)

    assert {:ok, report} = Tune.evaluate(study)

    assert [
             %{scores: %{check: 1}},
             %{id: "missing", status: :error},
             %{id: "2", status: :error},
             %{id: "3", status: :error}
           ] = report.observations

    assert {:error, _} = Tune.compare(study, %Result{}, split: :test)
    assert {:error, _} = Tune.tune(study)
    assert {:error, _} = Tune.evaluate(study, :bad)
    assert {:error, _} = Tune.compare(study, %Result{}, [])
  end

  test "source failures propagate at each entry point and a cancelled factory stays closed" do
    for source <- [fn -> :invalid end, fn -> raise "source failed" end, fn -> throw(:closed) end] do
      assert {:error, %Error.Invalid.Dataset{}} =
               Tune.replay(source) |> Tune.score(:v, & &1) |> Tune.evaluate()

      study =
        Tune.new(%{x: 1}, run: & &1.x)
        |> Tune.data(test: source, validation: source)
        |> Tune.score(:v, & &1)

      assert {:error, %Error.Invalid.Dataset{}} =
               Tune.compare(study, %Result{value: %{x: 2}}, split: :test)

      assert {:error, %Error.Invalid.Dataset{}} =
               study |> Tune.vary(x: 1..2) |> Tune.search(:grid) |> Tune.tune()
    end

    owner = self()

    source = fn ->
      send(owner, :opened)
      [@row]
    end

    study =
      Tune.new(%{}, run: & &1, cancel: fn -> true end)
      |> Tune.data(test: source)
      |> Tune.score(:v, & &1)

    assert {:ok, %{stop_reason: :cancelled}} = Tune.evaluate(study)
    assert {:ok, %{complete?: false}} = Tune.compare(study, %Result{}, split: :test)
    refute_received :opened
  end

  test "empty, capped or exhausted comparison never invokes the runner" do
    study =
      Tune.new(%{}, run: fn _ -> raise "unreachable" end)
      |> Tune.data(test: [])
      |> Tune.score(:v, & &1)

    assert {:error, _} = Tune.compare(study, %Result{}, split: :test)

    assert {:ok, %{rows: rows}} =
             study |> Tune.limit(cases: 0) |> Tune.compare(%Result{}, split: :test)

    assert rows == %{}

    assert {:ok, %{baseline: %{stop_reason: :model_call_limit}}} =
             study |> Tune.limit(model_calls: 0) |> Tune.compare(%Result{}, split: :test)
  end

  test "builders accumulate declarations and reject invalid shapes with ArgumentError" do
    study = Tune.new(%{}, model: "first", model: "second", teacher: "teacher")
    assert study.models == %{model: "first", teacher: "teacher"}

    assert study |> Tune.data(train: [1]) |> Tune.data(test: [2]) |> Map.fetch!(:data) ==
             %{train: [1], test: [2]}

    assert_raise ArgumentError, "unknown data role :holdout", fn ->
      Tune.data(study, holdout: [1])
    end

    assert Tune.select(study, weighted: [a: 2, b: 0.5]).selector == {:weighted, %{a: 2, b: 0.5}}

    for selector <- [
          [best: :a],
          [weighted: [a: 1], tie: :first],
          [weighted: %{a: 1}],
          [weighted: []],
          [weighted: [:a]],
          [weighted: [a: 0]]
        ] do
      assert_raise ArgumentError, fn -> Tune.select(study, selector) end
    end

    assert_raise ArgumentError, "run: expected a function of arity 1 or 2", fn ->
      Tune.new(%{}, run: fn _, _, _ -> :ok end)
    end
  end

  test "invalid callback contracts fail safely" do
    study = Tune.replay([@row])
    assert_raise ArgumentError, fn -> Tune.score(study, :x, 1) end
    assert_raise ArgumentError, fn -> Tune.score(study, :x, & &1, range: {1, 1}) end
    assert_raise ArgumentError, fn -> Tune.score(study, :x, & &1, argument: :prediction) end
    assert_raise ArgumentError, fn -> Tune.select(study, weighted: [x: -1]) end
    assert_raise ArgumentError, fn -> Tune.score(Tune.score(study, :x, & &1), :x, & &1) end
    assert_raise ArgumentError, fn -> Tune.search(study, :grid, [:x]) end

    for metric <- [
          fn _ -> throw(:stopped) end,
          fn _ -> %{score: 1, calls: []} end,
          fn _ -> %{score: 1, judge_calls: [:bad]} end,
          String
        ] do
      {:ok, report} = study |> Tune.score(:invalid, metric) |> Tune.evaluate()
      assert [%{status: :error}] = report.observations
    end

    assert {:ok, %{selected_score: 1.0}} =
             study
             |> Tune.score(:x, fn _, nil -> {:ok, 1} end, argument: :prediction)
             |> Tune.evaluate()
  end

  test "reject wrong search strategy before any work" do
    generic = Tune.new(%{a: 1}, run: & &1)

    for study <- [
          generic,
          Tune.search(generic, :unknown),
          Tune.search(generic, :genetic),
          generic |> Tune.vary(a: :invalid) |> Tune.search(:genetic)
        ] do
      assert {:error, _} = Tune.tune(study)
    end
  end

  test "preview selects a predictor, rejects non-predictor parameters and incompatible programs" do
    {:ok, base} =
      Predictor.new(signature: [inputs: [q: Zoi.string()], outputs: [a: Zoi.string()]])

    {:ok, other} =
      Predictor.new(signature: [inputs: [x: Zoi.string()], outputs: [a: Zoi.string()]])

    {:ok, program} = Tune.KNN.new(base, pool: [])
    assert {:error, _} = Tune.KNN.new(program, pool: [])
    assert {:error, _} = Tune.preview(Tune.new(base), %{})
    assert {:error, _} = Tune.tune(Tune.new(base))
    assert {:error, _} = Tune.new(base) |> Tune.search(:unknown) |> Tune.tune()

    config = [
      adapter: Tune.Adapter.Chat,
      model: Transport.model(),
      request_options: Transport.request_options(:unused)
    ]

    study = Tune.new(program, model: config)
    assert {:ok, _} = Tune.preview(study, {"root", %{q: "question"}})

    for bad <- [%{}, {"knn_pool", %{}}, {"absent", %{}}],
        do: assert({:error, _} = Tune.preview(study, bad))

    typed =
      Tune.new(base, model: config)
      |> Tune.data(test: [%{input: %{q: "q"}}])
      |> Tune.score(:q, fn _ -> 1 end)

    assert {:error, _} = Tune.compare(typed, %Result{value: other}, split: :test)
    assert {:ok, %{observations: []}} = typed |> Tune.limit(cases: 0, steps: 1) |> Tune.evaluate()
  end

  test "predictor rejects invalid definitions, error replies and invalid inputs before dispatch" do
    assert {:error, _} = Predictor.new(signature: :invalid)
    assert {:error, _} = Predictor.new(signature: [], unknown: true)
    {:ok, sig} = Tune.Signature.new(inputs: [q: Zoi.string()], outputs: [a: Zoi.string()])
    {:ok, predictor} = Predictor.new(signature: sig)
    stub = Transport.script([Transport.chat(a: "answer")])

    {:ok, config} =
      Tune.ModelConfig.new(
        model: Transport.model(),
        adapter: Tune.Adapter.Chat,
        request_options: Transport.request_options(stub)
      )

    assert {:error, _} = Predictor.call(predictor, %{}, config)
    assert {:ok, step} = Predictor.call(predictor, %{q: "q"}, config, 30_000)
    assert length(Transport.requests(stub)) == 1
    {:ok, prepared} = Predictor.prepare(predictor, %{q: "q"}, config)
    assert {:error, _} = Predictor.finish(prepared, %{step.response | error: :failed})
  end
end
