defmodule Tune do
  @moduledoc """
  Lazy evaluation and search pipelines for Elixir values and LLM programs.

  Start with `new/2`, add declarations, and end with `preview/2`, `evaluate/2`,
  `tune/1`, `compare/3`, or `verify/1`. Builder calls only return a new
  `%Tune{}` value.
  """

  alias Tune.Artifact
  alias Tune.Comparison
  alias Tune.Error
  alias Tune.Input
  alias Tune.Limits
  alias Tune.Pipeline.Compiler
  alias Tune.Result
  alias Tune.Score

  @enforce_keys [:target]
  defstruct target: nil,
            runner: nil,
            on_progress: nil,
            cancel: nil,
            data: %{},
            variations: %{},
            scores: [],
            selector: nil,
            strategy: nil,
            limits: %{},
            models: %{},
            metadata: %{}

  @type t :: %__MODULE__{
          target: term(),
          runner: function() | :replay | nil,
          on_progress: (map() -> term()) | nil,
          cancel: (-> boolean()) | nil,
          data: map(),
          variations: map(),
          scores: [map()],
          selector: term(),
          strategy: term(),
          limits: map(),
          models: map(),
          metadata: map()
        }

  @typedoc "The report from `verify/1`. Kept as an alias of `Tune.Verification.t()`."
  @type verification :: Tune.Verification.t()

  @model_roles [:model, :teacher, :proposal]
  @options Zoi.keyword(
             [
               run: Zoi.function() |> Zoi.nullable(),
               on_progress: Zoi.function(arity: 1) |> Zoi.nullable(),
               cancel: Zoi.function(arity: 0) |> Zoi.nullable(),
               metadata: Zoi.map() |> Zoi.default(%{})
             ] ++ for(role <- @model_roles, do: {role, Zoi.any()}),
             unrecognized_keys: :error
           )
  @data_roles [:train, :validation, :test]
  @split_roles @data_roles
               |> Enum.map(&inspect/1)
               |> then(&"#{Enum.join(Enum.drop(&1, -1), ", ")}, or #{List.last(&1)}")

  @doc """
  Creates a lazy Tune pipeline.

  Without `run:`, the target must be a `Tune.Program` or predictor. With
  `run:`, pass a function of arity 1 or 2. Tune calls it with the candidate
  value, or with the candidate value and the case input, and passes its return
  value to the scores as the output. A raised error marks only that case as
  failed. `:model`, `:teacher` and `:proposal` set the model configurations.
  If an option repeats, the first value wins.
  """
  @spec new(term(), keyword()) :: t()
  def new(target, opts \\ []) when is_list(opts) do
    parsed =
      case Input.options(@options, opts, :new, :first) do
        {:ok, values} -> values
        {:error, error} -> raise ArgumentError, Exception.message(error)
      end

    if parsed[:run] && not is_function(parsed[:run], 1) && not is_function(parsed[:run], 2),
      do: raise(ArgumentError, "run: expected a function of arity 1 or 2")

    %__MODULE__{
      target: target,
      runner: parsed[:run],
      on_progress: parsed[:on_progress],
      cancel: parsed[:cancel],
      models: parsed |> Keyword.take(@model_roles) |> Map.new(),
      metadata: parsed[:metadata]
    }
  end

  @doc "Adds named train, validation, or test data without consuming it."
  @spec data(t(), keyword() | map()) :: t()
  def data(%__MODULE__{} = tune, data) when is_list(data) or is_map(data) do
    data = Map.new(data)

    case Map.keys(data) -- @data_roles do
      [] -> :ok
      [role | _] -> raise ArgumentError, "unknown data role #{inspect(role)}"
    end

    Enum.each(data, fn {role, source} -> validate_source!(role, source) end)
    %{tune | data: Map.merge(tune.data, data)}
  end

  @doc """
  Builds an evaluation study from saved rows with `input` and `output` fields.

  Rows may also provide `id` and `expected`. Pass an Enumerable or a zero-arity
  factory. Score saved output with a function that takes `(case, output)`.
  """
  @spec replay(Enumerable.t() | (-> Enumerable.t()), keyword()) :: t()
  def replay(rows, opts \\ []), do: Tune.Replay.study(rows, opts)

  @doc "Declares named values that a search strategy can change."
  @spec vary(t(), keyword() | map()) :: t()
  def vary(%__MODULE__{} = tune, variations) when is_list(variations) or is_map(variations) do
    variations = Map.new(variations)

    if Enum.any?(variations, fn {name, _value} -> not is_atom(name) end) do
      raise ArgumentError, "variation names must be atoms"
    end

    %{tune | variations: Map.merge(tune.variations, variations)}
  end

  @doc """
  Adds one uniquely named score.

  A one-argument function receives the output. A two-argument function or
  module receives `(case, output)`. Use `argument: :prediction` to give a
  two-argument scorer the prediction instead. The prediction is `nil` if
  the runner did not return one.
  """
  @spec score(t(), atom(), function() | module() | struct(), keyword()) :: t()
  def score(%__MODULE__{} = tune, name, metric, opts \\ [])
      when is_atom(name) and is_list(opts) do
    if Enum.any?(tune.scores, &(&1.name == name)) do
      raise ArgumentError, "duplicate score name #{inspect(name)}"
    end

    %{tune | scores: tune.scores ++ [Score.new!(name, metric, opts)]}
  end

  @doc """
  Selects the score policy used to compare candidates.

  Pass one score name, or `weighted: [name: weight, ...]` with positive
  weights. Any other value raises `ArgumentError`.
  """
  @spec select(t(), atom() | [{:weighted, [{atom(), number()}]}]) :: t()
  def select(%__MODULE__{} = tune, name) when is_atom(name),
    do: %{tune | selector: {:score, name}}

  def select(%__MODULE__{} = tune, weighted: [_ | _] = weights) do
    if Enum.all?(weights, &positive_weight?/1),
      do: %{tune | selector: {:weighted, Map.new(weights)}},
      else: raise(ArgumentError, "weighted selection requires score names and positive weights")
  end

  def select(%__MODULE__{}, selector) do
    raise ArgumentError,
          "expected a score name or weighted: [name: weight], got #{inspect(selector)}"
  end

  @doc "Selects a search strategy without starting it."
  @spec search(t(), atom() | module(), keyword()) :: t()
  def search(%__MODULE__{} = tune, strategy, opts \\ [])
      when is_atom(strategy) and is_list(opts) do
    unless Keyword.keyword?(opts),
      do: raise(ArgumentError, "search options must be a keyword list")

    %{tune | strategy: {strategy, opts}}
  end

  @doc """
  Adds explicit work limits.

  Accepted keys are `:model_calls`, `:evaluations`, `:cases`, `:steps`,
  `:concurrency`, `:row_timeout` and `:row_calls` (milliseconds for
  `:row_timeout`), `:deadline` in milliseconds or `:infinity`, and `:seed`.
  Unknown keys and invalid values raise `ArgumentError`.
  """
  @spec limit(t(), keyword() | map()) :: t()
  def limit(%__MODULE__{} = tune, limits) when is_list(limits) or is_map(limits) do
    case Limits.cast(Map.new(limits)) do
      {:ok, limits} -> %{tune | limits: Map.merge(tune.limits, limits)}
      {:error, errors} -> raise ArgumentError, Input.format(errors)
    end
  end

  @doc "Prepares one inspectable prompt without making a model call."
  @spec preview(t(), map() | {String.t(), map()}) ::
          {:ok, Tune.Prepared.t()} | {:error, Exception.t()}
  def preview(%__MODULE__{} = tune, input) do
    Compiler.preview(tune, input)
  end

  @doc """
  Evaluates the pipeline target on test data, or on an explicit data role.

  Pass `split: role` as with `compare/3`, for example
  `evaluate(study, split: :validation)`. A bare role such as
  `evaluate(study, :validation)` is also accepted.
  """
  @spec evaluate(t(), role | [{:split, role}]) ::
          {:ok, Tune.Evaluation.t()} | {:error, Exception.t()}
        when role: :train | :validation | :test
  def evaluate(tune, split \\ :test)

  def evaluate(%__MODULE__{} = tune, split: role) when role in @data_roles,
    do: Compiler.evaluate(tune, role)

  def evaluate(%__MODULE__{} = tune, role) when role in @data_roles,
    do: Compiler.evaluate(tune, role)

  def evaluate(%__MODULE__{}, opts) when is_list(opts),
    do: split_error("expected only split: #{@split_roles}, got #{inspect(opts)}")

  def evaluate(%__MODULE__{}, role),
    do: split_error("expected #{@split_roles}, got #{inspect(role)}")

  @doc "Runs the selected search and returns one immutable result."
  @spec tune(t()) :: {:ok, Result.t()} | {:error, Exception.t()}
  def tune(%__MODULE__{} = tune), do: Compiler.tune(tune)

  @doc """
  Compares the original target and a search result or saved artifact on an explicit split.

  For a saved artifact, Tune loads it into the original target before running the comparison.
  """
  @spec compare(t(), Result.t() | Artifact.t(), keyword()) ::
          {:ok, Comparison.t()} | {:error, Exception.t()}
  def compare(%__MODULE__{} = tune, %type{} = candidate, opts) when type in [Result, Artifact] do
    case opts do
      [split: split] when split in @data_roles ->
        Compiler.compare(tune, candidate, split)

      _ ->
        split_error("expected only split: #{@split_roles}, got #{inspect(opts)}")
    end
  end

  @doc """
  Verifies a search on finite, disjoint datasets. Reads each source once.

  Requires validation and test cases. Rejects repeated inputs and explicit IDs,
  incomplete stages and failed checks. Scores both targets again on validation,
  keeps the original on ties and evaluates only the selected value on test.
  The search, validation and test share one deadline and managed call limit.

  Returns a `Tune.Verification` report.

  Use `verify/1` and `dump_verified/1` to decide whether to deploy a search
  result. `tune/1`, `compare/3` and `dump/1` run the same steps one at a time
  and export the result without a validation check.
  """
  @spec verify(t()) :: {:ok, verification()} | {:error, Exception.t()}
  def verify(%__MODULE__{} = tune), do: Tune.Pipeline.Verification.run(tune)

  @doc """
  Builds an artifact only for the candidate selected by `verify/1`.

  Pass the original, trusted report. A validation tie or loss returns
  `:keep_baseline`. Incomplete or inconsistent evidence returns an error.
  The host decides whether the test evidence justifies using the artifact.
  This function does not rerun the study or authenticate external data.

  A plain map with the same fields as `Tune.Verification` is still accepted
  for reports from earlier Tune versions. This form is deprecated.
  """
  @spec dump_verified(Tune.Verification.t() | map()) ::
          {:ok, Artifact.t()} | :keep_baseline | {:error, Exception.t()}
  def dump_verified(report), do: Tune.Pipeline.Verification.dump(report)

  @doc "Builds a versioned artifact from a completed tuning result."
  @spec dump(Result.t()) :: {:ok, Artifact.t()} | {:error, Exception.t()}
  def dump(%Result{} = result), do: Artifact.from_result(result)

  @doc "Validates an artifact and applies it to fresh application code."
  @spec load(Artifact.t(), term()) :: {:ok, term()} | {:error, Exception.t()}
  def load(%Artifact{} = artifact, fresh_target), do: Artifact.apply(artifact, fresh_target)

  defp split_error(message),
    do: {:error, Error.Invalid.Option.exception(option: :split, message: message)}

  defp positive_weight?({name, weight}) when is_atom(name) and is_number(weight),
    do: weight > 0

  defp positive_weight?(_), do: false

  defp validate_source!(_role, source) when is_function(source, 0), do: :ok

  defp validate_source!(role, source) do
    if is_nil(Enumerable.impl_for(source)) do
      raise ArgumentError, "#{role} data must implement Enumerable or be a zero-arity function"
    end
  end
end
