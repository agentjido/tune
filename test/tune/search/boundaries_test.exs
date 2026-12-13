defmodule Tune.Search.BoundariesTest do
  use ExUnit.Case, async: true

  alias Tune.Error
  alias Tune.Examples.Support.Transport
  alias Tune.Optimizers
  alias Tune.Predictor

  defmodule Static do
    @behaviour Tune.Program
    defstruct [:signature]
    @impl true
    def signature(program), do: program.signature
    @impl true
    def parameters(_), do: %{}
    @impl true
    def put_parameters(program, _), do: program
    @impl true
    def call(_, input, exec), do: {:ok, %{"reply" => input["question"]}, exec}
  end

  setup do
    {:ok, target} =
      Predictor.new(signature: [inputs: [question: Zoi.string()], outputs: [reply: Zoi.string()]])

    stub = Transport.respond_with(fn _ -> Transport.chat(reply: "yes") end)

    model = [
      model: Transport.model(),
      adapter: Tune.Adapter.Chat,
      request_options: Transport.request_options(stub)
    ]

    {:ok, model: model, stub: stub, target: target}
  end

  test "GEPA rejects an empty selection before validation", ctx do
    for {target, options} <- [
          {ctx.target, [predictors: []]},
          {%Static{signature: ctx.target.signature}, []}
        ] do
      study =
        Tune.new(target, model: ctx.model, proposal: ctx.model)
        |> Tune.data(
          train: [%{input: %{question: "train"}}],
          validation: [%{input: %{question: "verify"}}]
        )
        |> Tune.score(:ok, fn _ -> flunk("baseline evaluated") end)
        |> Tune.search(Optimizers.GEPA, options)
        |> Tune.limit(model_calls: 10)

      assert {:error, error} = Tune.tune(study)
      assert %Error.Invalid.Option{option: :predictors} = Map.get(error, :cause, error)
      assert Transport.requests(ctx.stub) == []
    end
  end

  test "zero cases stops all program strategies before opening a required dataset", ctx do
    empty = fn -> flunk("opened a dataset") end

    for {strategy, opts} <- [
          {Optimizers.SIMBA, []},
          {Optimizers.GEPA, []},
          {Optimizers.COPRO, []},
          {Optimizers.MIPROv2, [accept_score: 1]},
          {Optimizers.InferRules, [accept_score: 1]}
        ] do
      study =
        Tune.new(ctx.target, model: ctx.model, teacher: ctx.model, proposal: ctx.model)
        |> Tune.data(train: empty, validation: empty)
        |> Tune.score(:ok, fn _ -> 1 end)
        |> Tune.search(strategy, opts)
        |> Tune.limit(cases: 0, model_calls: 20)

      assert {:error, %Error.Optimization.Failed{cause: %{limit: :cases}, report: report}} =
               Tune.tune(study)

      assert report.stop_reason == :case_limit
      refute report.complete?
      assert report.calls == %{}
      assert Transport.requests(ctx.stub) == []
    end
  end

  test "integer spaces preserve direction when detecting empty ranges" do
    for range <- [10..1//1, 1..10//-1] do
      assert {:error, %Error.Invalid.Definition{}} = Tune.Space.new(range)
    end

    assert {:ok, reverse} = Tune.Space.new(10..2//-2)
    assert Tune.Space.valid?(reverse, 8)
    refute Tune.Space.valid?(reverse, 7)
    assert {:ok, ^reverse} = Tune.Space.new(2..10//2)
  end

  test "a partial initial population keeps its best candidate and reports the cap" do
    for cap <- [5, 100] do
      study =
        Tune.new(%{x: 0}, run: & &1.x)
        |> Tune.data(validation: [nil])
        |> Tune.vary(x: 0..100)
        |> Tune.score(:value, & &1)
        |> Tune.search(:genetic, population_size: 100, generations: 0, candidate_concurrency: 2)
        |> Tune.limit(evaluations: cap)

      assert {:ok, result} = Tune.tune(study)
      assert length(result.history) == cap
      assert result.best.value.x == Enum.max(Enum.map(result.history, & &1.value.x))
      assert result.complete? == (cap == 100)
      assert result.stop_reason == if(cap == 100, do: :completed, else: :evaluation_limit)
    end
  end

  test "comparison ties are independent of row order without rounding away real changes" do
    for direction <- [:minimize, :maximize] do
      original = [0.0, 0.3, 0.9]
      rotated = [0.3, 0.9, 0.0]

      for {a, b} <- [{original, rotated}, {rotated, original}] do
        assert %{status: :tied, delta: delta, baseline_mean: mean, challenger_mean: mean} =
                 compare(a, b, direction)

        assert delta == 0
      end

      changed = [0.0, 0.3, 0.90000000000001]
      forward = compare(original, changed, direction)
      reverse = compare(changed, original, direction)
      assert forward.delta == -reverse.delta
      assert forward.status == if(direction == :maximize, do: :improved, else: :regressed)
      refute reverse.status == forward.status
    end
  end

  defp compare(a, b, direction) do
    study =
      Tune.new(a, run: fn values, i -> Enum.at(values, i) end)
      |> Tune.data(test: Enum.map(0..2, &%{input: &1}))
      |> Tune.score(:value, & &1, direction: direction)

    {:ok, report} = Tune.compare(study, %Tune.Result{value: b}, split: :test)
    report.metrics.value
  end
end
