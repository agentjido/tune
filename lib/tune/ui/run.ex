defmodule Tune.UI.Run do
  @moduledoc "An in-memory workbench run and its current outcome."

  @enforce_keys [:id, :study_id, :mode, :status, :inserted_at]
  defstruct [
    :id,
    :study_id,
    :mode,
    :status,
    :result,
    :artifact,
    :error,
    :inserted_at,
    :started_at,
    :finished_at,
    :source_run_id,
    :study_snapshot,
    :evidence,
    cancel_requested?: false,
    progress: %{rows: 0, candidates: 0, generations: 0}
  ]

  @type t :: %__MODULE__{
          id: String.t(),
          study_id: String.t(),
          mode: :evaluate | :tune | :compare | :verify,
          status: :queued | :running | :completed | :partial | :failed | :cancelled,
          result:
            Tune.Evaluation.t()
            | Tune.Result.t()
            | Tune.Comparison.t()
            | %{required(:selected) => :baseline | :candidate, optional(atom()) => term()}
            | nil,
          artifact: Tune.Artifact.t() | nil,
          error: term(),
          inserted_at: DateTime.t(),
          started_at: DateTime.t() | nil,
          finished_at: DateTime.t() | nil,
          source_run_id: String.t() | nil,
          study_snapshot: Tune.UI.Study.t() | nil,
          evidence: map() | nil,
          cancel_requested?: boolean(),
          progress: map()
        }
  @doc false
  @spec summary(t()) :: map()
  def summary(run) do
    study = run.study_snapshot
    evidence = run.evidence || %{}
    config = if study, do: study.config, else: %{}

    %{
      id: run.id,
      study_id: run.study_id,
      mode: run.mode,
      status: run.status,
      inserted_at: run.inserted_at,
      name: evidence[:study_name] || (study && study.name) || run.study_id,
      revision: recorded_revision(run, config),
      splits: evidence[:splits] || [],
      score: score(run.result),
      partial_reason: partial_reason(run),
      evaluation?: match?(%Tune.Evaluation{}, run.result)
    }
  end

  defp recorded_revision(%{artifact: %{parameters: %{"threshold" => selected}}}, %{
         "threshold" => start
       })
       when is_integer(start) and is_integer(selected) and start != selected,
       do: "Threshold #{start} → #{selected}"

  defp recorded_revision(_run, config), do: revision(config)

  @doc false
  @spec revision(map()) :: String.t() | nil
  def revision(%{"threshold" => n}) when is_integer(n), do: "Threshold #{n}"
  def revision(%{"revision" => revision}) when is_binary(revision), do: revision

  def revision(%{"metric" => metric} = config)
      when metric in ["normalized_match", "token_f1"] and not is_map_key(config, "instructions"),
      do: metric

  def revision(%{"model" => model}) when is_binary(model), do: model
  def revision(_), do: nil

  defp score(%Tune.Evaluation{selected_score: score}), do: score
  defp score(%Tune.Result{best: %{evaluation: %{selected_score: score}}}), do: score
  defp score(%{test: %Tune.Evaluation{selected_score: score}}), do: score
  defp score(_result), do: nil

  @doc false
  @spec partial_reason(t() | map()) :: atom() | nil
  def partial_reason(%__MODULE__{status: :partial, result: %{stop_reason: reason}}), do: reason

  def partial_reason(%__MODULE__{status: :partial, result: %Tune.Comparison{} = report}) do
    Enum.find_value([report.baseline, report.challenger], fn side ->
      if not side.complete?, do: side.stop_reason
    end)
  end

  def partial_reason(_run), do: nil
end
