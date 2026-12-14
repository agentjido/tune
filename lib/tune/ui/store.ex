defmodule Tune.UI.Store do
  @moduledoc false
  use GenServer

  alias Tune.UI.Run
  alias Tune.UI.Study

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @spec list_studies() :: [Study.t()]
  def list_studies, do: GenServer.call(__MODULE__, :list_studies)

  @spec get_study(String.t()) :: Study.t() | nil
  def get_study(id), do: GenServer.call(__MODULE__, {:get_study, id})

  @spec create_study(map()) :: {:ok, Study.t()} | {:error, Exception.t()}
  def create_study(attrs), do: GenServer.call(__MODULE__, {:create_study, attrs})

  @spec update_study(String.t(), map()) :: {:ok, Study.t()} | {:error, Exception.t()}
  def update_study(id, attrs), do: GenServer.call(__MODULE__, {:update_study, id, attrs})

  @spec list_runs() :: [Run.t()]
  def list_runs, do: GenServer.call(__MODULE__, :list_runs)

  def run_summaries, do: GenServer.call(__MODULE__, :run_summaries)

  def comparisons, do: GenServer.call(__MODULE__, :comparisons)

  def remember_comparison(base, candidate, path),
    do: GenServer.call(__MODULE__, {:remember_comparison, base, candidate, path})

  def cancel_requested?(id), do: GenServer.call(__MODULE__, {:cancel_requested?, id})

  def increment(id, key, amount), do: GenServer.call(__MODULE__, {:increment, id, key, amount})

  def record_dataset(id, split, stage, dataset),
    do: GenServer.call(__MODULE__, {:dataset, id, split, stage, dataset})

  @spec get_run(String.t()) :: Run.t() | nil
  def get_run(id), do: GenServer.call(__MODULE__, {:get_run, id})

  @spec create_run(String.t(), :evaluate | :tune | :compare | :verify, map()) :: {:ok, Run.t()}
  def create_run(study_id, mode, attrs),
    do: GenServer.call(__MODULE__, {:create_run, study_id, mode, attrs})

  @spec update_run(String.t(), map()) :: :ok
  def update_run(id, attrs), do: GenServer.call(__MODULE__, {:update_run, id, attrs})

  @impl true
  def init(_opts), do: {:ok, %{studies: %{}, runs: %{}, comparisons: []}}

  @impl true
  def handle_call(:list_studies, _from, state) do
    {:reply, sorted(state.studies), state}
  end

  def handle_call({:get_study, id}, _from, state),
    do: {:reply, Map.get(state.studies, id), state}

  def handle_call({:create_study, attrs}, _from, state) do
    case Study.new(attrs) do
      {:ok, study} ->
        {:reply, {:ok, study}, put_in(state.studies[study.id], study)}

      error ->
        {:reply, error, state}
    end
  end

  def handle_call({:update_study, id, attrs}, _from, state) do
    case Map.fetch(state.studies, id) do
      {:ok, study} ->
        case Study.update(study, attrs) do
          {:ok, updated} ->
            {:reply, {:ok, updated}, put_in(state.studies[id], updated)}

          error ->
            {:reply, error, state}
        end

      :error ->
        {:reply, not_found("study"), state}
    end
  end

  def handle_call(:list_runs, _from, state), do: {:reply, sorted(state.runs), state}

  def handle_call(:run_summaries, _from, state),
    do: {:reply, Enum.map(sorted(state.runs), &Run.summary/1), state}

  def handle_call(:comparisons, _from, state),
    do: {:reply, Map.get(state, :comparisons, []), state}

  def handle_call({:remember_comparison, base, candidate, path}, _from, state) do
    entry = %{base: base, candidate: candidate, path: path}

    history =
      [entry | Map.get(state, :comparisons, [])]
      |> Enum.uniq_by(&{&1.base.id, &1.candidate.id})
      |> Enum.take(20)

    {:reply, :ok, Map.put(state, :comparisons, history)}
  end

  def handle_call({:cancel_requested?, id}, _from, state),
    do: {:reply, state.runs[id].cancel_requested?, state}

  def handle_call({:increment, id, key, amount}, _from, state) do
    {:reply, :ok, update_in(state.runs[id].progress[key], &(&1 + amount))}
  end

  def handle_call({:dataset, id, split, stage, dataset}, _from, state) do
    updated =
      update_in(state.runs[id].evidence.datasets[split], &Map.put(&1 || %{}, stage, dataset))

    {:reply, :ok, updated}
  end

  def handle_call({:get_run, id}, _from, state),
    do: {:reply, Map.get(state.runs, id), state}

  def handle_call({:create_run, study_id, mode, attrs}, _from, state) do
    now = DateTime.utc_now()

    run = %Run{
      id: id("run"),
      study_id: study_id,
      mode: mode,
      status: :queued,
      inserted_at: now,
      source_run_id: attrs[:source_run_id],
      study_snapshot: attrs[:study_snapshot]
    }

    {:reply, {:ok, run}, put_in(state.runs[run.id], run)}
  end

  def handle_call({:update_run, id, attrs}, _from, state) do
    updated = state.runs |> Map.fetch!(id) |> then(&struct(&1, attrs))
    {:reply, :ok, put_in(state.runs[id], updated)}
  end

  defp sorted(values) do
    values
    |> Map.values()
    |> Enum.sort_by(& &1.inserted_at, {:desc, DateTime})
  end

  defp id(prefix),
    do: "#{prefix}-#{System.unique_integer([:positive, :monotonic])}"

  defp not_found(kind),
    do: {:error, Tune.Error.Invalid.Definition.exception(message: "#{kind} was not found")}
end
