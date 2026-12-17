defmodule Tune.Search.HostGEPA do
  @moduledoc false
  alias Tune.Error
  alias Tune.ModelConfig
  alias Tune.Optimizers.Proposals
  alias Tune.Optimizers.Reflective
  alias Tune.Optimizers.Shared
  alias Tune.Pipeline.Verification
  alias Tune.Score.Selector
  alias Tune.Search.Generic
  alias Tune.Search.Program.Context
  alias Tune.Search.Study

  @fields [
    parameter: Zoi.atom() |> Zoi.required(),
    objective: Tune.Input.nonblank_string() |> Zoi.required()
  ]

  @doc "Runs GEPA with the host runner and the supplied search limits."
  @spec run(Tune.t(), keyword(), map()) :: {:ok, Tune.Result.t()} | {:error, Exception.t()}
  def run(tune, options, limits) do
    study =
      Study.new(limits: limits, seed: Map.get(limits, :seed, 0), metadata: %{strategy: :gepa})

    with {:ok, config} <- Shared.options(Reflective.options(@fields), options),
         :ok <- validate(tune, config.parameter),
         {:ok, proposal} <- ModelConfig.new(tune.models.proposal),
         {:ok, selector} <- Selector.compile(tune.scores, tune.selector),
         {:ok, data} <-
           Verification.snapshot(
             tune.data,
             nil,
             Study.evaluation_limits(study),
             [
               :train,
               :validation
             ],
             :normalized
           ) do
      ctx =
        Context.new(
          optimizer: :gepa,
          study: study,
          selector: selector,
          scores: tune.scores,
          train: data.train,
          validation: data.validation,
          host: {tune.runner, config.parameter},
          run_options: [
            models: %{proposal: proposal},
            max_steps: limits[:steps] || 32,
            timeout: 60_000
          ]
        )

      case Reflective.run(%{config | use_merge: false}, tune.target, [component(config)], ctx) do
        {:ok, _, ctx} ->
          Generic.result(ctx.study,
            metadata: %{
              seed: study.seed,
              seen_inputs: Verification.inputs(data.train ++ data.validation),
              models: %{"proposal" => ModelConfig.describe(proposal)},
              notes: Context.notes(ctx)
            }
          )

        {:error, error, _} ->
          {:error, error}
      end
    else
      {:stopped, reason} -> {:error, Context.limit_error(reason)}
      error -> error
    end
  rescue
    error in Error.Invalid.Dataset -> {:error, error}
  end

  defp validate(tune, key) do
    cond do
      not is_function(tune.runner, 2) ->
        Shared.option_error(:run, "GEPA requires a two-argument runner")

      not is_map(tune.target) or key == :__struct__ or not is_binary(Map.get(tune.target, key)) ->
        Shared.option_error(:parameter, "choose a text field on the target")

      not String.valid?(Map.fetch!(tune.target, key)) or
          String.trim(Map.fetch!(tune.target, key)) == "" ->
        Shared.option_error(:parameter, "expected a nonempty instruction")

      tune.variations != %{} ->
        Shared.option_error(:vary, "GEPA uses a single parameter")

      is_nil(tune.models[:proposal]) ->
        Shared.option_error(:proposal, "a proposal model is required")

      is_nil(tune.limits[:model_calls]) ->
        Shared.option_error(:model_calls, "set a model call limit")

      true ->
        :ok
    end
  end

  defp component(%{parameter: key, objective: task}) do
    %{
      name: Atom.to_string(key),
      get: &Map.fetch!(&1, key),
      put: fn target, text -> {:ok, Map.replace!(target, key, text)} end,
      propose: fn ctx, current, feedback -> Proposals.reflect(ctx, task, current, feedback) end
    }
  end
end
