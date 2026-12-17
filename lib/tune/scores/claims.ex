defmodule Tune.Scores.Claims do
  @moduledoc """
  Structured evidence for context and entity recall, factual correctness and noise.
  The judge classifies each item. Tune computes the ratio from its decisions.
  A case permits up to 32 contexts and 64 items per list in one request.
  """
  @behaviour Tune.Score
  alias Tune.Score.Judge
  @enforce_keys [:metric, :judge]
  defstruct [:metric, :judge, :timeout, :concurrency, contexts: :input]

  @type t :: %__MODULE__{
          metric: atom(),
          judge: struct(),
          timeout: pos_integer(),
          concurrency: pos_integer(),
          contexts: :input | :output
        }

  @recall [:context_recall, :entity_recall]
  @factual [:factual_precision, :factual_recall, :factual_f1]
  @noise [:noise_relevant, :noise_irrelevant]
  @flags Zoi.array(Zoi.boolean())
  @recall_schema Zoi.object(%{"supported" => @flags})
  @factual_schema Zoi.object(%{"correct" => @flags, "covered" => @flags})
  @noise_schema Zoi.object(%{
                  "claims" =>
                    Zoi.array(
                      Zoi.object(%{
                        "correct" => Zoi.boolean(),
                        "relevant" => Zoi.boolean(),
                        "irrelevant" => Zoi.boolean()
                      })
                    )
                })

  @metrics @recall ++ @factual ++ @noise
  @doc "Builds a claim metric with a judge and a source for retrieved contexts."
  @spec new(atom(), keyword()) :: {:ok, t()} | {:error, Exception.t()}
  def new(metric, opts) when metric in @metrics do
    with {:ok, fields} <- Judge.configure_contexts(opts),
         do: {:ok, struct!(__MODULE__, Map.put(fields, :metric, metric))}
  end

  def new(_, _), do: Judge.invalid("invalid claim metric")

  @impl true
  def model_calls?(_), do: true

  @impl true
  def score(%{metric: metric} = score, row, output) do
    with {:ok, reference} <- Judge.text(row.expected, :reference),
         {:ok, data} <- evidence(score, row, output) do
      {instruction, schema} = contract(metric)

      Judge.decide(
        score,
        row,
        instruction <> " Use each distinct item once. Limit each list to 64 items.",
        Map.put(data, :reference, reference),
        schema,
        &measure(metric, &1)
      )
    end
  end

  defp evidence(%{metric: metric}, _, output) when metric in @factual do
    with {:ok, text} <- Judge.text(output, :response), do: {:ok, %{response: text}}
  end

  defp evidence(score, row, output) do
    with {:ok, contexts} <- Judge.contexts(score.contexts, row, output),
         true <- length(contexts) <= 32 do
      add_response(score.metric, output, %{contexts: contexts})
    else
      false -> Judge.invalid("at most 32 contexts are allowed")
      error -> error
    end
  end

  defp add_response(metric, _, data) when metric in @recall, do: {:ok, data}

  defp add_response(_, output, data) do
    with {:ok, text} <- Judge.text(output, :response), do: {:ok, Map.put(data, :response, text)}
  end

  defp contract(:context_recall),
    do:
      {"For each factual claim in the reference, mark supported if entailed by any context.",
       @recall_schema}

  defp contract(:entity_recall),
    do:
      {"For each distinct entity in the reference, mark supported if present in the contexts.",
       @recall_schema}

  defp contract(metric) when metric in @factual do
    {"For each response claim mark correct if supported by the reference. For each reference claim mark covered if supported by the response.",
     @factual_schema}
  end

  defp contract(_) do
    {"Classify each response claim. Mark correct if entailed by the reference. Mark relevant or irrelevant if supported by contexts in that class. A context is relevant if it supports a reference claim.",
     @noise_schema}
  end

  defp measure(metric, object) when metric in @recall do
    with {:ok, rate} <- ratio(object, :supported), do: %{score: rate.value, details: rate}
  end

  defp measure(metric, object) when metric in @factual do
    with {:ok, p} <- ratio(object, :correct), {:ok, r} <- ratio(object, :covered) do
      %{score: factual(metric, p.value, r.value), details: %{precision: p, recall: r}}
    end
  end

  defp measure(metric, object) do
    claims = Judge.field(object, :claims)

    if bounded?(claims) and Enum.all?(claims, &valid_claim?/1) do
      positions =
        for {claim, index} <- Enum.with_index(claims, 1), noisy?(metric, claim), do: index

      %{
        score: length(positions) / length(claims),
        details: %{incorrect_positions: positions, total: length(claims)}
      }
    else
      Judge.invalid("expected 1 to 64 classified claims")
    end
  end

  defp valid_claim?(item),
    do: Enum.all?([:correct, :relevant, :irrelevant], &is_boolean(Judge.field(item, &1)))

  defp noisy?(:noise_relevant, item),
    do: not Judge.field(item, :correct) and Judge.field(item, :relevant)

  defp noisy?(:noise_irrelevant, item),
    do:
      not Judge.field(item, :correct) and Judge.field(item, :irrelevant) and
        not Judge.field(item, :relevant)

  defp ratio(object, key) do
    flags = Judge.field(object, key)

    if bounded?(flags) and Enum.all?(flags, &is_boolean/1) do
      count = Enum.count(flags, & &1)
      {:ok, %{count: count, total: length(flags), value: count / length(flags)}}
    else
      Judge.invalid("expected 1 to 64 #{key} decisions")
    end
  end

  defp bounded?(items), do: is_list(items) and length(items) in 1..64
  defp factual(:factual_precision, p, _), do: p
  defp factual(:factual_recall, _, r), do: r
  defp factual(:factual_f1, p, r) when p + r == 0, do: 0.0
  defp factual(:factual_f1, p, r), do: 2 * p * r / (p + r)
end
