defmodule Tune.PublicAPI.OptimizersTest do
  use Plumbline.APICase, async: true

  public_api Tune.Optimizers.Anything do
    @spec from_text(Zoi.schema(), String.t()) :: :error | {:ok, term()}
    @spec to_text(Tune.Parameter.t() | Zoi.schema(), term()) :: String.t()
  end

  public_api Tune.Optimizers.Avatar do
  end

  public_api Tune.Optimizers.BootstrapFewShot do
    @spec build(map(), Tune.t(), [Tune.Case.t()], Tune.Search.Program.Context.t()) ::
            {:error, term(), Tune.Search.Program.Context.t()}
            | {:ok, Tune.t(), Tune.Search.Program.Context.t()}
  end

  public_api Tune.Optimizers.BootstrapFewShotWithOptuna do
  end

  public_api Tune.Optimizers.BootstrapFewShotWithRandomSearch do
  end

  public_api Tune.Optimizers.COPRO do
  end

  public_api Tune.Optimizers.Checkpoint do
    @struct contract: :required, iteration: :required, state: :required, study: :required
    @type t() :: %Tune.Optimizers.Checkpoint{
            contract: tuple(),
            iteration: non_neg_integer(),
            state: term(),
            study: Tune.Search.Study.t()
          }
  end

  public_api Tune.Optimizers.Ensemble do
  end

  internal(Tune.Optimizers.ExampleSets)

  public_api Tune.Optimizers.GEPA do
  end

  public_api Tune.Optimizers.InferRules do
    @spec with_rules(String.t(), [String.t()]) :: String.t()
  end

  public_api Tune.Optimizers.KNNFewShot do
  end

  public_api Tune.Optimizers.LabeledFewShot do
  end

  public_api Tune.Optimizers.MIPROv2 do
  end

  public_api Tune.Optimizers.Playbook do
    @spec check_growth(map(), [String.t()], [String.t()]) :: :ok | {:error, String.t()}
  end

  public_api Tune.Optimizers.Proposals do
    @spec contrast(
            Tune.Search.Program.Context.t(),
            String.t(),
            String.t(),
            String.t(),
            String.t()
          ) ::
            {String.t() | nil, Tune.Search.Program.Context.t()}
    @spec describe(Tune.Predictor.t()) :: String.t()
    @spec evidence([Tune.Case.t()], non_neg_integer()) :: String.t()
    @spec instructions(Tune.Search.Program.Context.t(), Tune.Predictor.t(), keyword()) ::
            {[String.t()], Tune.Search.Program.Context.t()}
    @spec lessons(
            Tune.Search.Program.Context.t(),
            String.t(),
            [String.t()],
            String.t(),
            pos_integer()
          ) :: {[String.t()] | nil, Tune.Search.Program.Context.t()}
    @spec max_text() :: pos_integer()
    @spec reflect(Tune.Search.Program.Context.t(), String.t(), String.t(), String.t()) ::
            {String.t() | nil, Tune.Search.Program.Context.t()}
    @spec rewrite(Tune.Search.Program.Context.t(), String.t(), String.t(), String.t()) ::
            {String.t() | nil, Tune.Search.Program.Context.t()}
    @spec rules(Tune.Search.Program.Context.t(), String.t(), String.t(), pos_integer()) ::
            {[String.t()], Tune.Search.Program.Context.t()}
    @spec value(Tune.Search.Program.Context.t(), String.t(), String.t(), String.t(), String.t()) ::
            {String.t() | nil, Tune.Search.Program.Context.t()}
  end

  public_api Tune.Optimizers.Reflective do
    @spec run(map(), map(), [component()], Tune.Search.Program.Context.t()) ::
            {:error, term(), Tune.Search.Program.Context.t()}
            | {:ok, map(), Tune.Search.Program.Context.t()}
    @type component() :: %{
            name: String.t(),
            get: (map() -> String.t()),
            put: (map(), String.t() -> {:error, term()} | {:ok, map()}),
            propose: (Tune.Search.Program.Context.t(), String.t(), String.t() ->
                        {String.t() | nil, Tune.Search.Program.Context.t()})
          }
  end

  public_api Tune.Optimizers.SIMBA do
  end

  internal(Tune.Optimizers.Shared)

  public_api Tune.Optimizers.SignatureOptimizer do
  end

  public_api Tune.Optimizers.TPE do
    @function new: 1
    @spec new(%{required(String.t()) => pos_integer()}, keyword()) :: t()
    @spec suggest(t(), [{choice(), number()}], Tune.Search.Program.Context.t()) ::
            {choice(), Tune.Search.Program.Context.t()}
    @struct gamma: :optional,
            n_candidates: :optional,
            n_startup: :optional,
            prior_weight: :optional,
            space: :optional
    @type choice() :: %{required(String.t()) => non_neg_integer()}
    @type t() :: %Tune.Optimizers.TPE{
            gamma: float(),
            n_candidates: pos_integer(),
            n_startup: non_neg_integer(),
            prior_weight: float(),
            space: %{required(String.t()) => pos_integer()}
          }
  end
end
