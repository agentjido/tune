defmodule Tune.Scores.Answer do
  @moduledoc """
  Normalized exact match or token F1 on a response and reference.
  Accepts plain text or the fields `output.response` and `expected.reference`.
  Case, punctuation and whitespace are ignored. Repeated tokens count.
  """
  @behaviour Tune.Score
  alias Tune.Score.Judge
  defstruct metric: :exact

  @type t :: %__MODULE__{metric: :exact | :f1}

  @impl true
  def score(%{metric: metric}, row, output) when metric in [:exact, :f1] do
    with {:ok, answer} <- Judge.text(output, :response),
         {:ok, reference} <- Judge.text(row.expected, :reference),
         [_ | _] = a <- tokens(answer),
         [_ | _] = b <- tokens(reference) do
      value(metric, a, b)
    else
      _ -> Judge.invalid("expected two answers with words or numbers")
    end
  end

  def score(_, _, _), do: Judge.invalid("unknown answer metric")

  defp tokens(text) do
    text
    |> String.normalize(:nfc)
    |> String.downcase()
    |> String.split(~r/[^\p{L}\p{M}\p{N}]+/u, trim: true)
  end

  defp value(:exact, a, b), do: if(a == b, do: 1.0, else: 0.0)

  defp value(:f1, a, b) do
    expected = Enum.frequencies(b)

    matches =
      Enum.reduce(Enum.frequencies(a), 0, fn {word, n}, sum ->
        sum + min(n, Map.get(expected, word, 0))
      end)

    2 * matches / (length(a) + length(b))
  end
end
