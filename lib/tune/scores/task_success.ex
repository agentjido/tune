defmodule Tune.Scores.TaskSuccess do
  @moduledoc "One structured judge verdict over a bounded task, outcome, response and tool timeline."
  @behaviour Tune.Score
  alias Tune.AgentTrace
  alias Tune.Score.Judge

  @enforce_keys [:judge]
  defstruct [:judge, :timeout, :concurrency]

  @type t :: %__MODULE__{judge: struct(), timeout: pos_integer(), concurrency: pos_integer()}

  @schema Zoi.object(%{
            "success" => Zoi.boolean(),
            "score" => Zoi.number(),
            "reasoning" => Zoi.string(),
            "failure_modes" => Zoi.array(Zoi.string()) |> Zoi.optional()
          })

  @doc "Builds a task success score with the configured judge."
  @spec new(keyword()) :: {:ok, t()} | {:error, Exception.t()}
  def new(opts) do
    with {:ok, fields} <- Judge.configure(opts), do: {:ok, struct!(__MODULE__, fields)}
  end

  @impl true
  def model_calls?(_), do: true

  @impl true
  def score(score, row, output) do
    with :ok <- AgentTrace.unambiguous([row.input, row.expected]),
         {:ok, calls} <- AgentTrace.calls(row, output),
         {:ok, data} <- evidence(row, output, calls) do
      Judge.decide(
        score,
        row,
        "Assess task success against the expected outcome and rubric. Return success, score from 0 to 1, reasoning and optional failure_modes.",
        data,
        @schema,
        &verdict/1
      )
    end
  end

  defp evidence(row, output, calls) do
    data = %{
      task: Judge.field(row.input, :task),
      user_input: Judge.field(row.input, :user_input),
      outcome: Judge.field(row.expected, :outcome),
      rubric: Judge.field(row.expected, :rubric),
      response: Judge.field(output, :response),
      status: Judge.field(output, :status),
      errors: Tune.Case.field(output, :errors, []),
      tools: Enum.map(calls, &Map.take(&1, [:name, :round, :status, :duration_ms, :seq])),
      tool_count: length(calls)
    }

    if valid?(data), do: {:ok, data}, else: Judge.invalid("invalid task evidence")
  end

  defp valid?(data) do
    Judge.valid_contexts?([data.task, data.user_input, data.response, data.outcome, data.status]) and
      (is_nil(data.rubric) or Judge.valid_contexts?([data.rubric])) and
      (data.errors == [] or Judge.valid_contexts?(data.errors))
  end

  defp verdict(object) do
    score = Judge.field(object, :score)
    success = Judge.field(object, :success)
    modes = Tune.Case.field(object, :failure_modes, [])

    with true <- is_boolean(success) and is_number(score) and score >= 0 and score <= 1,
         true <- modes == [] or Judge.valid_contexts?(modes),
         {:ok, reason} <- Judge.text(object, :reasoning) do
      %{score: score, feedback: reason, details: %{success: success, failure_modes: modes}}
    else
      _ -> Judge.invalid("invalid task verdict")
    end
  end
end
