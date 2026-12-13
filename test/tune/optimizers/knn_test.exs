defmodule Tune.Optimizers.KNNTest do
  use ExUnit.Case, async: true

  alias Tune
  alias Tune.Adapter
  alias Tune.Artifact
  alias Tune.Error
  alias Tune.Examples.Support.Transport
  alias Tune.KNN
  alias Tune.Optimizers.KNNFewShot
  alias Tune.Predictor

  defp config(stub),
    do: [
      model: Transport.model(),
      adapter: Adapter.Chat,
      request_options: Transport.request_options(stub)
    ]

  defp classifier do
    {:ok, predictor} =
      Predictor.new(signature: [inputs: [ticket: Zoi.string()], outputs: [label: Zoi.string()]])

    predictor
  end

  @pool [
    %{input: %{ticket: "refund my card payment"}, expected: %{label: "billing"}},
    %{input: %{ticket: "the app crashes on start"}, expected: %{label: "bug"}},
    %{input: %{ticket: "invoice payment failed twice"}, expected: %{label: "billing"}}
  ]

  defp echo_teacher do
    Transport.respond_with(fn body ->
      text = Transport.last_user_text(body)
      Transport.chat(label: if(text =~ "crash", do: "bug", else: "billing"))
    end)
  end

  defp knn(opts \\ []) do
    {:ok, program, report} =
      Tune.TestSupport.Search.run(classifier(),
        search: {KNNFewShot, Keyword.merge([k: 1], opts)},
        train: @pool,
        model: config(:unused)
      )

    assert report.calls == %{}
    program
  end

  test "construction makes no calls and declares the pool as a parameter" do
    program = knn()
    assert %KNN{} = program
    {:ok, parameters} = Tune.Program.parameters(program)
    assert Map.keys(parameters) |> Enum.sort() == ["knn_pool", "root"]
    assert length(parameters["knn_pool"].value) == 3
  end

  test "different inputs receive demos from their nearest neighbors, and teacher calls are counted" do
    teacher = echo_teacher()
    target = Transport.respond_with(fn _ -> Transport.chat(label: "billing") end)
    opts = [model: config(target), teacher: config(teacher), max_model_calls: 10]

    assert {:ok, crash} = Tune.Runtime.run(knn(), %{ticket: "it crashes when I start it"}, opts)
    assert crash.calls == %{teacher: 1, target: 1}

    assert Enum.map(crash.steps, &{&1.name, &1.role}) == [
             {"knn_bootstrap.root", :teacher},
             {"root", :target}
           ]

    assert {:ok, _payment} = Tune.Runtime.run(knn(), %{ticket: "card payment refund"}, opts)

    [crash_target, payment_target] = Transport.requests(target)
    assert Transport.prompt_text(crash_target) =~ "the app crashes on start"
    refute Transport.prompt_text(crash_target) =~ "refund my card payment"
    assert Transport.prompt_text(payment_target) =~ "refund my card payment"
    assert length(Transport.requests(teacher)) == 2
  end

  test "ties keep pool order and k bounds the neighbors" do
    teacher = echo_teacher()
    target = Transport.respond_with(fn _ -> Transport.chat(label: "billing") end)

    assert {:ok, result} =
             Tune.Runtime.run(knn(k: 2), %{ticket: "zzz"},
               model: config(target),
               teacher: config(teacher),
               max_model_calls: 10
             )

    assert result.calls == %{teacher: 2, target: 1}
    [first, second] = Transport.requests(teacher)
    assert Transport.last_user_text(first) =~ "refund my card payment"
    assert Transport.last_user_text(second) =~ "the app crashes on start"
  end

  test "running requires a teacher and an explicit call limit" do
    stub = Transport.respond_with(fn _ -> Transport.chat(label: "billing") end)

    assert {:error, %Error.Execution.Failed{cause: %Error.Invalid.Option{option: :teacher}}} =
             Tune.Runtime.run(knn(), %{ticket: "x"}, model: config(stub), max_model_calls: 5)

    assert {:error,
            %Error.Execution.Failed{cause: %Error.Invalid.Option{option: :max_model_calls}}} =
             Tune.Runtime.run(knn(), %{ticket: "x"}, model: config(stub), teacher: config(stub))

    assert Transport.requests(stub) == []
  end

  test "the call limit covers runtime bootstrap calls" do
    teacher = echo_teacher()
    target = Transport.respond_with(fn _ -> Transport.chat(label: "billing") end)

    assert {:error,
            %Error.Execution.Failed{
              cause: %Error.Execution.LimitReached{limit: :model_calls},
              result: result
            }} =
             Tune.Runtime.run(knn(k: 3), %{ticket: "x"},
               model: config(target),
               teacher: config(teacher),
               max_model_calls: 3
             )

    assert result.calls == %{teacher: 3}
    assert Transport.requests(target) == []
  end

  test "runs leave the program unchanged" do
    program = knn()
    teacher = echo_teacher()
    target = Transport.respond_with(fn _ -> Transport.chat(label: "billing") end)

    {:ok, _} =
      Tune.Runtime.run(program, %{ticket: "crash"},
        model: config(target),
        teacher: config(teacher),
        max_model_calls: 5
      )

    assert program.inner.demos == []
  end

  test "an incompatible pool is rejected and an empty pool runs without demos" do
    assert {:error, %Error.Invalid.Definition{}} =
             KNN.new(classifier(), pool: [%{input: %{text: "x"}}])

    {:ok, empty} = KNN.new(classifier(), pool: [])
    target = Transport.respond_with(fn _ -> Transport.chat(label: "billing") end)

    assert {:ok, result} =
             Tune.Runtime.run(empty, %{ticket: "x"},
               model: config(target),
               teacher: config(target),
               max_model_calls: 2
             )

    assert result.calls == %{target: 1}
  end

  test "the pool round-trips through an artifact into matching code" do
    {:ok, artifact} = Tune.dump(%Tune.Result{value: knn()})
    {:ok, json} = Artifact.encode(artifact)
    {:ok, decoded} = Artifact.decode(json)
    {:ok, fresh} = KNN.new(classifier(), pool: [], k: 1)

    assert {:ok, loaded} = Tune.load(decoded, fresh)
    assert loaded.pool.value == knn().pool.value
  end

  test "a custom vectorizer drives selection" do
    vectorizer = fn inputs -> [if(inputs["ticket"] =~ "invoice", do: 1, else: 0), 1] end
    teacher = echo_teacher()
    target = Transport.respond_with(fn _ -> Transport.chat(label: "billing") end)

    {:ok, _} =
      Tune.Runtime.run(knn(vectorizer: vectorizer), %{ticket: "invoice question"},
        model: config(target),
        teacher: config(teacher),
        max_model_calls: 5
      )

    [request] = Transport.requests(teacher)
    assert Transport.last_user_text(request) =~ "invoice payment failed twice"
  end

  test "a nested KNN retains its bootstrap demos and the complete trace scope" do
    target = echo_teacher()
    opts = [model: config(target), teacher: config(echo_teacher()), max_model_calls: 2]
    query = %{ticket: "card payment refund"}
    program = knn()
    {:ok, ensemble} = Tune.Ensemble.new([program])
    {:ok, nested} = Tune.Ensemble.new([ensemble])

    for {run, prefix} <- [{program, ""}, {ensemble, "m0."}, {nested, "m0.m0."}] do
      assert {:ok, result} = Tune.Runtime.run(run, query, opts)
      assert result.calls == %{teacher: 1, target: 1}

      assert Enum.map(result.steps, & &1.name) == [
               prefix <> "knn_bootstrap.root",
               prefix <> "root"
             ]
    end

    [direct, single, double] = Enum.map(Transport.requests(target), &Transport.prompt_text/1)
    assert direct =~ "refund my card payment"
    assert direct == single
    assert direct == double
  end

  test "a failed teacher preserves the labeled fallback for a custom vectorizer" do
    teacher = Transport.script([{:http_error, 422, %{"error" => %{"message" => "bad teacher"}}}])
    target = Transport.script([Transport.chat(label: "billing")])

    {:ok, program} =
      KNN.new(classifier(),
        pool: @pool,
        k: 1,
        max_labeled_demos: 1,
        vectorizer: fn _ -> %{"tie" => 1.0} end
      )

    assert {:ok, result} =
             Tune.Runtime.run(program, %{ticket: "test"},
               model: config(target),
               teacher: config(teacher),
               max_model_calls: 2
             )

    assert result.calls == %{target: 1, teacher: 1}
    assert Transport.prompt_text(hd(Transport.requests(target))) =~ "refund my card payment"
  end
end
