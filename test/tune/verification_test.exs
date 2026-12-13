defmodule Tune.VerificationTest do
  use ExUnit.Case, async: true

  alias Tune.Examples.Support.Transport

  defp study do
    owner = self()

    Tune.new(%{v: 0},
      run: fn c, i ->
        send(owner, {:ran, c.v, i})
        c.v
      end
    )
    |> Tune.data(validation: [%{id: "v", input: 1}], test: [%{id: "t", input: 0}])
    |> Tune.vary(v: 0..1)
    |> Tune.score(:loss, fn row, out -> abs(row.input - out) end, direction: :minimize)
    |> Tune.search(:grid)
  end

  test "selection uses validation only, even if test favors the original" do
    assert {:ok, report} = Tune.verify(study())
    assert report.selected == :candidate
    assert report.value.v == 1
    assert report.validation.metrics.loss.delta == -1
    assert report.test.summaries.loss.mean == 1
    assert report.calls == %{}
    assert_received {:ran, 1, 0}
    refute_received {:ran, 0, 0}
  end

  test "rejects reused inputs, changed labels, IDs and partial data before a callback" do
    for data <- [
          [test: [%{id: "v", input: 5}]],
          [test: [%{id: "t", input: 1, expected: "changed"}]],
          [train: [%{id: "x", input: 0}]],
          [train: [2, 2]],
          [test: []],
          [test: fn -> :bad end]
        ] do
      assert {:error, _} = study() |> Tune.data(data) |> Tune.verify()
    end

    assert {:error, _} =
             study()
             |> Tune.data(test: Stream.cycle([3]))
             |> Tune.limit(cases: 2)
             |> Tune.verify()

    refute_received {:ran, _, _}
  end

  test "live winners refuse training inputs in test without reopening sources" do
    parent = self()

    grid =
      study()
      |> Tune.data(
        validation: fn ->
          send(parent, :once)
          [1]
        end,
        test: [1]
      )

    assert {:ok, winner} = Tune.tune(grid)

    assert {:error, %{message: "test input was used during search"}} =
             Tune.compare(grid, winner, split: :test)

    assert_received :once
    refute_received :once
    assert {:ok, _} = Tune.compare(grid, winner, split: :validation)
  end

  test "holds the original on a tie and reads each source only once" do
    owner = self()

    data =
      for {role, i} <- [train: 2, validation: 0.5, test: 3],
          do:
            {role,
             fn ->
               send(owner, role)
               [i]
             end}

    assert {:ok, %{selected: :baseline, value: %{v: 0}}} =
             study() |> Tune.data(data) |> Tune.vary(v: [1]) |> Tune.verify()

    for {role, _} <- data do
      assert_received ^role
      refute_received ^role
    end

    assert_received {:ran, 0, 3}
    refute_received {:ran, 1, 3}
  end

  test "stops before test on cancellation, partial search and score errors" do
    assert {:error, _} = Tune.verify(%{study() | cancel: fn -> true end})
    assert {:error, _} = study() |> Tune.limit(evaluations: 1) |> Tune.verify()
    assert {:error, _} = Tune.replay([]) |> Tune.verify()

    assert {:error, _} =
             study()
             |> Tune.score(:bad, fn _ -> raise "failed" end)
             |> Tune.select(:loss)
             |> Tune.verify()

    refute_received {:ran, _, 0}
  end

  test "typed data is normalized before isolation checks and shares one call budget" do
    stub = Transport.respond_with(fn _ -> Transport.chat(label: "ok") end)

    {:ok, predictor} =
      Tune.Predictor.new(
        signature: [inputs: [ticket: Zoi.string()], outputs: [label: Zoi.string()]]
      )

    model = [
      model: Transport.model(),
      adapter: Tune.Adapter.Chat,
      request_options: Transport.request_options(stub)
    ]

    row = fn x -> %{input: %{ticket: x}, expected: %{label: "ok"}} end

    typed =
      Tune.new(predictor, model: model)
      |> Tune.data(train: [row.("a")], validation: [row.("b")], test: [row.("c")])
      |> Tune.score(:correct, fn _, out -> if out["label"] == "ok", do: 1, else: 0 end)
      |> Tune.search(:labeled_few_shot, k: 1)

    assert {:error, _} = typed |> Tune.data(test: [%{input: %{"ticket" => "a"}}]) |> Tune.verify()
    assert Transport.requests(stub) == []
    assert {:error, _} = typed |> Tune.limit(model_calls: 2) |> Tune.verify()
    assert length(Transport.requests(stub)) == 2
    assert {:ok, %{calls: %{target: 3}}} = typed |> Tune.limit(model_calls: 3) |> Tune.verify()
  end
end
