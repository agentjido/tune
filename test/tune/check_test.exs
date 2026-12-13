defmodule Tune.CheckTest do
  use ExUnit.Case, async: true
  alias Tune.Scores.Check
  alias Tune.Suite.Cases

  test "inclusive thresholds, Unicode, deterministic saved and callback results" do
    text = "💡 café"

    for {kind, expected, pass, fail} <- [
          {:equal, text, text, "x"},
          {:prefix, "💡", text, "café"},
          {:suffix, "é", text, "e"},
          {:regex, ~r/café$/u, text, "cafe"},
          {:graphemes, {6, 6}, text, text <> "!"},
          {:words, {2, 2}, text, "one"},
          {:edit_distance, {"café", 1}, "cafe", "cafe!"},
          {:edit_distance, {"kitten", 3}, "sitting", "sitting!"},
          {:contains_any, ["é", "x"], text, "cafe"},
          {:contains_all, ["é", "💡"], text, "é"},
          {:contains_none, ["a", "b"], "c", "abc"},
          {:latency_ms, 20, 20, 20.1}
        ] do
      metric = %Check{kind: kind, value: expected}
      rows = [%{input: pass, output: pass}, %{input: fail, output: fail}]
      live = Tune.new(:echo, run: fn _, input -> input end) |> Tune.data(test: rows)

      for study <- [live, Tune.replay(rows)] do
        assert {:ok, %{calls: calls, observations: [%{scores: %{v: 1}}, %{scores: %{v: 0}}]}} =
                 study |> Tune.score(:v, metric) |> Tune.evaluate()

        assert calls == %{}
      end
    end
  end

  test "missing fields and invalid limits are input failures, null is a value" do
    field = %Check{kind: :json, path: ["x", 0, :a], value: nil}
    assert %{score: 1} = Check.score(field, nil, ~s({"x":[{"a":null}]}))
    assert %{score: 0} = Check.score(field, nil, ~s({"x":[{"a":0}]}))

    for data <- ["{", "{}", ~s({"x":[]}), %{"x" => 1}, %{"x" => [%{}]}],
        do: assert({:error, _} = Check.score(field, nil, data))

    for {kind, value} <- [
          words: {1, 0},
          contains_any: [],
          regex: "unsafe",
          edit_distance: {"x", -1}
        ] do
      assert {:error, _} = Check.score(%Check{kind: kind, value: value}, nil, "a")
    end

    assert {:error, _} = Check.score(%Check{kind: :words, value: {0, 2}}, nil, 1)
  end

  @tag :tmp_dir
  test "load JSON and JSONL, preserve strings and show bad row locations", %{tmp_dir: dir} do
    row = %{id: "a", input: "text", expected: %{checks: %{"exact" => 1}}}
    path = Path.join(dir, "suite.jsonl")
    file = Path.join(dir, "suite.json")
    assert {:error, _} = Cases.load(path)
    File.write!(file, JSON.encode!([row]))
    File.write!(path, "\n" <> JSON.encode!(row) <> "\n")
    assert {:ok, rows} = Cases.load(path)
    assert {:ok, ^rows} = Cases.load(file)
    assert [%{id: "a", expected: %{"checks" => %{"exact" => 1}}}] = rows

    for bad <- [
          row,
          %{row | id: ""},
          %{row | id: "b", expected: %{checks: %{"x" => "System.halt()"}}},
          %{row | id: "c", expected: %{checks: []}}
        ] do
      File.write!(file, JSON.encode!([row, bad]))
      assert {:error, e} = Cases.load(file)
      assert Exception.message(e) =~ "suite.json index 1"
    end

    File.write!(path, "\n{")
    assert {:error, e} = Cases.load(path)
    assert Exception.message(e) =~ "suite.jsonl line 2"

    for body <- ["{}", "[]", "["] do
      File.write!(file, body)
      assert {:error, _} = Cases.load(file)
    end

    assert {:error, _} = Cases.load(__ENV__.file)
    assert {:error, _} = Cases.normalize(nil)
  end
end
