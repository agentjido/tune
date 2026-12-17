defmodule Tune.Optimizers.COPRO do
  @moduledoc """
  Coordinate instruction search over predictors.

  The unchanged program is evaluated first. Then, for `depth` rounds, each
  predictor in name order gets `breadth` proposed instructions from the
  proposal role. The first round proposes from the current instruction and
  training evidence; later rounds also see that predictor's earlier attempts
  and their validation scores. Each proposal is evaluated with the other
  predictors fixed at the incumbent, and a strictly better complete eligible
  result becomes the new incumbent before the next predictor is tried.

  Options: `:breadth` (default 4), `:depth` (default 2), `:evidence_examples`
  (default 3), and `:predictors` (names to search; default all).

  Differences from DSPy: candidates are scored on the explicit validation set,
  not the training set; proposals are one typed call returning a list rather
  than `n` sampled completions; no temperature is changed.
  """

  @behaviour Tune.Search.ProgramStrategy

  alias Tune.Optimizers.Proposals
  alias Tune.Optimizers.Shared
  alias Tune.Search.Program.Context

  @options Zoi.keyword(
             [
               breadth: Zoi.integer() |> Zoi.positive() |> Zoi.default(4),
               depth: Zoi.integer() |> Zoi.positive() |> Zoi.default(2),
               evidence_examples: Zoi.integer() |> Zoi.gte(0) |> Zoi.default(3),
               predictors:
                 Zoi.array(Zoi.string()) |> Zoi.min(1) |> Zoi.nullable() |> Zoi.default(nil)
             ],
             unrecognized_keys: :error
           )

  @impl true
  def init(opts), do: Shared.options(@options, opts)

  @impl true
  def requirements(_config),
    do: %{datasets: [:train, :validation], roles: [:proposal], model_calls?: true}

  @impl true
  def compile(config, program, %Context{} = ctx) do
    case target_names(config, program) do
      {:ok, names} -> search(config, program, names, ctx)
      {:error, error} -> {:error, error, ctx}
    end
  end

  @doc false
  @spec search(map(), Tune.Program.t(), list(), Tune.Search.Program.Context.t()) ::
          {:ok, Tune.Program.t(), Tune.Search.Program.Context.t()}
          | {:error, Exception.t(), Tune.Search.Program.Context.t()}
  def search(config, program, names, ctx) do
    {evaluation, ctx} = Context.evaluate_validation(ctx, program)

    {baseline_id, ctx} =
      Context.consider(ctx, program, evaluation, %{label: "baseline", parent: nil})

    evidence = Proposals.evidence(ctx.train, config.evidence_examples)
    state = %{current: program, current_id: baseline_id, attempts: Map.new(names, &{&1, []})}

    {_state, ctx} =
      Enum.reduce_while(1..config.depth, {state, ctx}, fn round, {state, ctx} ->
        {state, ctx} =
          Enum.reduce_while(names, {state, ctx}, fn name, {state, ctx} ->
            if Context.exhausted?(ctx),
              do: {:halt, {state, ctx}},
              else: {:cont, step(config, name, round, evidence, state, ctx)}
          end)

        if Context.exhausted?(ctx), do: {:halt, {state, ctx}}, else: {:cont, {state, ctx}}
      end)

    ctx = if Context.exhausted?(ctx), do: Context.stop(ctx, :budget_exhausted), else: ctx
    Context.best(ctx)
  end

  defp step(config, name, round, evidence, state, ctx) do
    current = Map.new(Shared.predictors(state.current)) |> Map.fetch!(name)

    {proposals, ctx} =
      Proposals.instructions(ctx, current,
        n: config.breadth,
        evidence: evidence,
        attempts: render_attempts(state.attempts[name])
      )

    Enum.reduce_while(proposals, {state, ctx}, fn instruction, {state, ctx} ->
      if Context.exhausted?(ctx) do
        {:halt, {state, ctx}}
      else
        {:ok, candidate} = Shared.put_instructions(state.current, %{name => instruction})
        {evaluation, ctx} = Context.evaluate_validation(ctx, candidate)
        before = Context.incumbent(ctx)

        {id, ctx} =
          Context.consider(ctx, candidate, evaluation, %{
            label: "#{name}@#{round}",
            parent: state.current_id,
            predictor: name,
            instruction: instruction
          })

        state = update_in(state.attempts[name], &[{instruction, evaluation.selected_score} | &1])

        state =
          if Context.incumbent(ctx) != before,
            do: %{state | current: candidate, current_id: id},
            else: state

        {:cont, {state, ctx}}
      end
    end)
  end

  defp render_attempts([]), do: "None."

  defp render_attempts(attempts) do
    attempts
    |> Enum.reverse()
    |> Enum.map_join("\n", fn {instruction, score} ->
      "score #{if score, do: Float.round(score * 1.0, 4), else: "ineligible"}: #{instruction}"
    end)
  end

  defp target_names(%{predictors: nil}, program),
    do: {:ok, Enum.map(Shared.predictors(program), &elem(&1, 0))}

  defp target_names(%{predictors: names}, program) do
    declared = Enum.map(Shared.predictors(program), &elem(&1, 0))

    case names -- declared do
      [] -> {:ok, Enum.sort(names)}
      unknown -> Shared.option_error(:predictors, "unknown predictors: #{inspect(unknown)}")
    end
  end
end
