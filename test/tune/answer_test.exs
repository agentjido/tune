defmodule Tune.AnswerTest do
  use ExUnit.Case, async: true
  alias Tune.Scores.Answer
  alias Tune.Scores.Classification

  test "normalized exact and token overlap retain accents, order and multiplicity" do
    row = %{expected: %{reference: "Café déjà café!"}}
    assert Answer.score(%Answer{}, row, %{"response" => " CAFÉ, déjà café "}) == 1
    assert Answer.score(%Answer{}, row, "café café déjà") == 0
    assert Answer.score(%Answer{metric: :f1}, row, "café café café") == 2 / 3

    for text <- [nil, "", "???", <<255>>] do
      assert {:error, _} = Answer.score(%Answer{}, row, text)
    end

    assert {:error, _} = Answer.score(%Answer{metric: :bad}, row, "answer")

    assert {:ok, result} =
             Tune.replay([%{input: 0, output: "a b", expected: "b c"}])
             |> Tune.score(:overlap, %Answer{metric: :f1})
             |> Tune.evaluate()

    assert result.selected_score == 0.5
  end

  test "accuracy and macro F1 include rare and predicted-only classes" do
    pairs = [{"x", "x"}, {"x", "x"}, {"x", "y"}, {"z", "x"}]
    assert {:ok, report} = Classification.report(pairs)
    assert report.accuracy == 0.5
    assert report.classes["x"] == %{support: 3, precision: 2 / 3, recall: 2 / 3, f1: 2 / 3}
    assert report.classes["y"].support == 0
    assert report.classes["z"].f1 == 0
    assert_in_delta report.macro_f1, 2 / 9, 1.0e-10
    assert Classification.score(%Classification{}, %{expected: %{label: "a"}}, "a") == 1
    assert Classification.score(%Classification{}, %{expected: "a"}, %{label: "A"}) == 0
    assert {:error, _} = Classification.score(%Classification{}, %{expected: "a"}, nil)

    for bad <- [[], [{"", "x"}], [{"ok", nil}], [:x]] do
      assert {:error, _} = Classification.report(bad)
    end
  end
end
