defmodule Tune.Optimizers.Checkpoint do
  @moduledoc """
  A trusted, in-memory pause point for GEPA and Optimize Anything.

  Keep this private to the running BEAM. It retains training data, the search
  history and callback context. Never log, serialize or deploy it. The host
  chooses whether to keep it. Use a Tune artifact to deploy learned values.
  """

  alias Tune.Optimizers.Shared

  @derive {Inspect, only: [:iteration]}
  @enforce_keys [:iteration, :contract, :state, :study]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          iteration: non_neg_integer(),
          contract: tuple(),
          state: term(),
          study: Tune.Search.Study.t()
        }

  @doc false
  @spec prepare(map(), term(), Tune.Search.Program.Context.t()) ::
          {:ok, map(), term()} | {:error, Exception.t()}
  def prepare(config, target, ctx) do
    if Map.has_key?(config, :resume) or Map.has_key?(config, :on_checkpoint) do
      contract = {
        Map.drop(config, [:resume, :on_checkpoint]),
        target,
        ctx.optimizer,
        ctx.train,
        ctx.validation,
        ctx.host,
        ctx.run_options,
        ctx.scores,
        ctx.selector,
        Map.drop(ctx.study.limits, [:cancel, :on_progress, :on_dataset, :deadline])
      }

      case config[:resume] do
        nil ->
          {:ok, Map.put(config, :contract, contract), :start}

        %__MODULE__{contract: ^contract} = saved ->
          study = %{saved.study | limits: ctx.study.limits, expires_at: ctx.study.expires_at}

          {:ok, Map.put(config, :contract, contract),
           {saved.state, %{ctx | study: study}, saved.iteration + 1}}

        _ ->
          Shared.option_error(:resume, "checkpoint does not match this search")
      end
    else
      {:ok, config, :start}
    end
  end

  @doc false
  @spec pause?(map(), non_neg_integer(), term(), Tune.Search.Program.Context.t()) :: boolean()
  def pause?(config, iteration, state, ctx) do
    if callback = config[:on_checkpoint] do
      saved = %__MODULE__{
        iteration: iteration,
        state: state,
        contract: config.contract,
        study: %{ctx.study | limits: %{}, expires_at: nil}
      }

      callback.(saved) == :halt
    else
      false
    end
  end
end
