defmodule Tune.UI.Runner do
  @moduledoc false

  alias Tune.UI.Evidence
  alias Tune.UI.Registry
  alias Tune.UI.Store
  alias Tune.UI.Study

  @splits [:test, :validation, :train]

  @doc "Prepares the study and starts a supervised run in the selected mode."
  @spec start(Study.t(), :evaluate | :tune | :compare | :verify, keyword()) ::
          {:ok, Tune.UI.Run.t()} | {:error, term()}
  def start(%Study{} = study, mode, opts \\ [])
      when mode in [:evaluate, :tune, :compare, :verify] do
    with {:ok, prepared, winner, split, attrs} <- prepare(study, mode, opts),
         {:ok, run} <- Store.create_run(study.id, mode, attrs) do
      case Task.Supervisor.start_child(Tune.UI.TaskSupervisor, fn ->
             execute(run.id, prepared, mode, winner, split)
           end) do
        {:ok, _pid} ->
          {:ok, run}

        {:error, _reason} = error ->
          finish(run.id, error)
          error
      end
    end
  end

  @doc "Lists the data splits available for this study and recipe."
  @spec available_splits(Study.t()) :: [atom()]
  def available_splits(%Study{} = study) do
    splits = if study.recipe in ["saved_responses", "agent_traces"], do: [:test], else: @splits
    Enum.filter(splits, &(Map.get(study.data, &1, []) != []))
  end

  @doc "Finds the latest completed or partial search for the requested study."
  @spec latest_search(String.t()) :: map() | nil
  def latest_search(study_id) do
    Store.run_summaries()
    |> Enum.find(fn run ->
      run.study_id == study_id and run.mode == :tune and run.status in [:completed, :partial]
    end)
    |> case do
      nil -> nil
      run -> Store.get_run(run.id)
    end
  end

  @doc "Requests cancellation of the run at its next cancellation check."
  @spec cancel(String.t()) :: :ok
  def cancel(id), do: Store.update_run(id, %{cancel_requested?: true})

  defp prepare(study, :compare, opts) do
    with {:ok, split} <- comparison_split(study, opts[:split]),
         {:ok, source} <- search_run(study.id, opts[:from]) do
      original = %{source.study_snapshot | data: study.data}
      {:ok, original, source.result, split, %{source_run_id: source.id}}
    end
  end

  defp prepare(study, :evaluate, opts) do
    splits = available_splits(study)
    chosen = Keyword.get(opts, :split, List.first(splits))

    case Enum.find(splits, &(chosen in [&1, to_string(&1)])) do
      nil -> invalid("evaluation data is required for the selected split")
      split -> {:ok, study, nil, split, %{study_snapshot: study}}
    end
  end

  defp prepare(%{recipe: recipe}, mode, _opts)
       when recipe in ["saved_responses", "agent_traces"] and mode in [:tune, :verify],
       do: invalid("saved outputs support evaluation only")

  defp prepare(study, mode, _opts) when mode in [:tune, :verify] do
    {:ok, study, nil, nil, %{study_snapshot: %{study | data: %{}}}}
  end

  defp comparison_split(study, requested) do
    case Enum.find(available_splits(study), &(requested in [&1, to_string(&1)])) do
      nil -> invalid("choose a dataset split with rows for comparison")
      split -> {:ok, split}
    end
  end

  defp search_run(study_id, run_id) do
    run = if run_id, do: Store.get_run(run_id), else: latest_search(study_id)

    if comparable_search?(run, study_id),
      do: {:ok, run},
      else: invalid("complete a search before comparison")
  end

  defp comparable_search?(
         %{study_id: id, mode: :tune, status: status, result: %Tune.Result{}},
         id
       ),
       do: status in [:completed, :partial]

  defp comparable_search?(_run, _id), do: false

  defp invalid(message), do: {:error, Tune.Error.Invalid.Definition.exception(message: message)}

  defp execute(run_id, study, mode, winner, split) do
    Store.update_run(run_id, %{status: :running, started_at: DateTime.utc_now()})

    outcome =
      with {:ok, recipe} <- Registry.fetch(study.recipe),
           {:ok, pipeline} <- recipe.build(study) do
        splits = run_splits(pipeline, mode, split)
        pipeline = Evidence.capture(pipeline, study, splits, run_id)
        previous = pipeline.on_progress
        previous_cancel = pipeline.cancel

        pipeline = %{
          pipeline
          | on_progress: fn event ->
              if previous, do: previous.(event)
              track(run_id, event)
            end,
            cancel: fn ->
              Store.cancel_requested?(run_id) or
                (previous_cancel != nil and previous_cancel.())
            end
        }

        terminal(pipeline, mode, winner, split)
      end

    finish(run_id, outcome)
  rescue
    error -> finish(run_id, {:error, error})
  catch
    kind, reason -> finish(run_id, {:error, {kind, reason}})
  end

  @doc "Lists the data splits used by the selected run mode."
  @spec run_splits(map(), atom(), atom() | nil) :: [atom()]
  def run_splits(%{data: data}, :verify, _split),
    do: Enum.filter([:train, :validation, :test], &Map.has_key?(data, &1))

  def run_splits(%{runner: nil, data: data}, :tune, _split),
    do: Enum.filter([:train, :validation], &Map.has_key?(data, &1))

  def run_splits(_pipeline, :tune, _split), do: [:validation]
  def run_splits(_pipeline, _mode, split), do: [split]

  defp terminal(pipeline, :verify, _winner, _split) do
    with {:ok, report} <- Tune.verify(pipeline) do
      case Tune.dump_verified(report) do
        {:ok, artifact} -> {:ok, report, artifact}
        :keep_baseline -> {:ok, report, nil}
        {:error, error} -> {:error, error}
      end
    end
  end

  defp terminal(pipeline, :tune, _winner, _split) do
    with {:ok, result} <- Tune.tune(pipeline) do
      case Tune.dump(result) do
        {:ok, artifact} -> {:ok, result, artifact}
        {:error, error} -> {:ok, result, nil, error}
      end
    end
  end

  defp terminal(pipeline, :compare, winner, split),
    do: Tune.compare(pipeline, winner, split: split)

  defp terminal(pipeline, :evaluate, _winner, split), do: Tune.evaluate(pipeline, split)

  defp track(id, %{event: :rows_evaluated, rows: rows}),
    do: Store.increment(id, :rows, length(rows))

  defp track(id, %{event: :candidate_evaluated}), do: Store.increment(id, :candidates, 1)
  defp track(id, %{event: :generation_evaluated}), do: Store.increment(id, :generations, 1)
  defp track(_id, _event), do: :ok

  defp finish(run_id, {:ok, result, artifact}), do: finish(run_id, {:ok, result, artifact, nil})

  defp finish(run_id, {:ok, result, artifact, error}) do
    Store.update_run(run_id, %{
      status: status(result),
      result: result,
      artifact: artifact,
      error: error,
      finished_at: DateTime.utc_now()
    })
  end

  defp finish(run_id, {:ok, result}), do: finish(run_id, {:ok, result, nil})

  defp finish(
         run_id,
         {:error,
          %Tune.Error.Optimization.Failed{report: %Tune.Result{stop_reason: :cancelled} = report}}
       ),
       do: finish(run_id, {:ok, report})

  defp finish(
         run_id,
         {:error, %Tune.Error.Optimization.Failed{report: %Tune.Result{} = report} = error}
       ) do
    Store.update_run(run_id, %{
      status: :failed,
      result: report,
      error: error,
      finished_at: DateTime.utc_now()
    })
  end

  defp finish(run_id, {:error, error}) do
    status = if Store.cancel_requested?(run_id), do: :cancelled, else: :failed
    Store.update_run(run_id, %{status: status, error: error, finished_at: DateTime.utc_now()})
  end

  defp status(%{stop_reason: :cancelled}), do: :cancelled
  defp status(%{baseline: %{stop_reason: :cancelled}}), do: :cancelled
  defp status(%{challenger: %{stop_reason: :cancelled}}), do: :cancelled
  defp status(%{complete?: false}), do: :partial
  defp status(_result), do: :completed
end
