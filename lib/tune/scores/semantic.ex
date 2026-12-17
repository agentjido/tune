defmodule Tune.Scores.Semantic do
  @moduledoc """
  Cosine similarity with an explicit ReqLLM embedding model.
  `:similarity` embeds a response and reference. `:relevancy` first generates
  questions from the response and averages their cosine to the original question.
  """
  @behaviour Tune.Score
  alias Tune.Score.Judge

  @enforce_keys [:metric, :embedding]
  defstruct [:metric, :embedding, :generator, :questions]

  @type t :: %__MODULE__{
          metric: :similarity | :relevancy,
          embedding: map(),
          generator: map() | nil,
          questions: 1..5
        }
  @schema Zoi.object(%{"questions" => Zoi.array(Zoi.string())})

  @doc "Configures embedding similarity or answer relevancy scoring."
  @spec new(atom(), keyword()) :: {:ok, t()} | {:error, Exception.t()}
  def new(metric, opts) when metric in [:similarity, :relevancy] do
    with true <- Keyword.keyword?(opts),
         {:ok, embedding} <- Judge.configure(opts[:embedding]),
         {:ok, generator} <- generator(metric, opts),
         n when n in 1..5 <- Keyword.get(opts, :questions, 3) do
      {:ok, %__MODULE__{metric: metric, embedding: embedding, generator: generator, questions: n}}
    else
      {:error, _} = error -> error
      _ -> Judge.invalid("expected embedding options and 1 to 5 questions")
    end
  end

  def new(_, _), do: Judge.invalid("unknown embedding metric")

  defp generator(:similarity, _), do: {:ok, nil}
  defp generator(:relevancy, opts), do: Judge.configure(opts[:judge])

  @impl true
  def model_calls?(_), do: true

  @impl true
  def score(score, row, output) do
    with {:ok, response} <- Judge.text(output, :response),
         {:ok, texts, calls} <- inputs(score, row, response) do
      embed(score.embedding, row, texts, calls)
    end
  end

  defp inputs(%{metric: :similarity}, row, response) do
    with {:ok, ref} <- Judge.text(row.expected, :reference), do: {:ok, [ref, response], []}
  end

  defp inputs(%{generator: gen, questions: n}, row, response) do
    with {:ok, user} <- Judge.text(row.input, :user_input),
         {:ok, prompt} <-
           Judge.prompt("Generate exactly #{n} questions that this response answers.", %{
             response: response
           }),
         :ok <- Judge.require_calls(row, 1),
         {:ok, obj, call} <- Judge.object(gen.judge, prompt, @schema, timeout: gen.timeout) do
      qs = Judge.field(obj, :questions)

      if Judge.valid_contexts?(qs) and length(qs) == n do
        {:ok, [user | qs], [call]}
      else
        {:error, error} = Judge.invalid("wrong number of generated questions")
        {:error, error, Judge.evidence([call])}
      end
    else
      {:error, error, call} -> {:error, error, Judge.evidence([Map.put(call, :error, error)])}
      error -> error
    end
  end

  defp embed(%{judge: judge, timeout: timeout}, row, texts, calls) do
    with :ok <- Judge.require_calls(row, 1 + length(calls)),
         {:ok, _} <- Judge.prompt("", texts) do
      opts = Keyword.merge(judge.request_options, return_usage: true, total_timeout: timeout)
      call = %{type: :embedding, model: judge.model_id}

      case ReqLLM.embed(judge.model, texts, opts) do
        {:ok, %{embedding: vectors, usage: usage}} ->
          result(vectors, length(texts), evidence(calls, Map.put(call, :usage, usage)))

        {:error, error} ->
          {:error, error, evidence(calls, Map.put(call, :error, error))}
      end
    else
      {:error, error} -> {:error, error, Judge.evidence(calls)}
    end
  end

  defp evidence(calls, call) do
    counts = if calls == [], do: %{embedding: 1}, else: %{judge: 1, embedding: 1}
    %{judge_calls: calls ++ [call], calls: counts}
  end

  defp result([first | rest] = vectors, n, evidence) do
    if length(vectors) == n and is_list(first) and Enum.all?(vectors, &valid?(&1, length(first))) do
      values = Enum.map(rest, &cosine(first, &1))
      Map.merge(evidence, %{score: Enum.sum(values) / length(rest), details: %{cosines: values}})
    else
      invalid_vectors(evidence)
    end
  end

  defp result(_, _, evidence), do: invalid_vectors(evidence)

  defp invalid_vectors(evidence) do
    {:error, error} = Judge.invalid("expected one nonzero vector of equal dimension per input")
    {:error, error, evidence}
  end

  defp valid?(v, size),
    do: is_list(v) and length(v) == size and Enum.all?(v, &is_number/1) and norm(v) > 0

  defp norm(v), do: :math.sqrt(dot(v, v))
  defp dot(a, b), do: Enum.sum(Enum.zip_with(a, b, &*/2))
  defp cosine(a, b), do: (dot(a, b) / (norm(a) * norm(b))) |> min(1.0) |> max(-1.0)
end
