defmodule Tune.PublicAPITest do
  use Plumbline.APICase, async: true

  internal(Inspect.Tune.Optimizers.Checkpoint)

  public_api Mix.Tasks.Tune.Ui do
  end

  public_api Tune.Adapter do
    @callback normalize_options(keyword()) :: {:error, Exception.t()} | {:ok, keyword()}
    @callback parse(Tune.Signature.t(), reply(), keyword()) ::
                {:error, Exception.t()} | {:ok, map()}
    @callback render(Tune.Signature.t(), [Tune.Demo.t()], map(), keyword()) ::
                {:error, Exception.t()} | {:ok, rendering()}
    @type rendering() :: %{context: ReqLLM.Context.t(), output: ReqLLM.Output.t()}
    @type reply() :: {:object, map()} | {:text, String.t()}
  end

  public_api Tune.Adapter.Chat do
  end

  public_api Tune.Adapter.JSON do
  end

  internal(Tune.Adapter.Text)

  public_api Tune.Adapter.XML do
  end

  public_api Tune.AgentTrace do
    @function from_atif: 2
    @function parse: 1
    @spec from_atif(term(), map(), map()) :: {:error, Exception.t()} | {:ok, map()}
    @spec parse(term(), keyword()) :: {:error, Exception.t()} | {:ok, map()}
  end

  internal(Tune.AgentTrace.ATIF)

  public_api Tune.Artifact do
    @function decode: 1
    @spec decode(String.t(), keyword()) :: {:error, Exception.t()} | {:ok, t()}
    @spec diff(t(), t()) :: {:error, Exception.t()} | {:ok, [String.t()]}
    @spec encode(t()) :: {:error, Exception.t()} | {:ok, String.t()}
    @spec new(map()) :: {:error, Exception.t()} | {:ok, t()}
    @spec validate(t()) :: :ok | {:error, Exception.t()}
    @struct parameters: :required,
            provenance: :optional,
            target_fingerprint: :required,
            version: :required
    @type t() :: %Tune.Artifact{
            parameters: map(),
            provenance: map(),
            target_fingerprint: String.t(),
            version: pos_integer()
          }
  end

  internal(Tune.Artifact.Generic)

  internal(Tune.Artifact.Program)

  public_api Tune.Candidate do
    @struct evaluation: :optional,
            id: :required,
            lineage: :optional,
            metadata: :optional,
            parameters: :required,
            value: :required
    @type t() :: %Tune.Candidate{
            evaluation: Tune.Evaluation.t() | nil,
            id: String.t(),
            lineage: map(),
            metadata: map(),
            parameters: map(),
            value: term()
          }
  end

  internal(Tune.CanonicalJSON)

  public_api Tune.Case do
    @spec input_key(t()) :: String.t()
    @spec normalize_all(Tune.Signature.t(), Enumerable.t()) ::
            {:error, Exception.t()} | {:ok, [t()]}
    @struct expected: :optional, id: :required, input: :required, metadata: :optional
    @type t() :: %Tune.Case{expected: term(), id: String.t(), input: term(), metadata: map()}
  end

  public_api Tune.Comparison do
    @struct baseline: :required,
            case_ids: :required,
            challenger: :required,
            complete?: :required,
            metrics: :required,
            rows: :required,
            split: :required
    @type classification() :: :error | :improved | :regressed | :tied | :unpaired
    @type t() :: %Tune.Comparison{
            baseline: Tune.Evaluation.t(),
            case_ids: [String.t()],
            challenger: Tune.Evaluation.t(),
            complete?: boolean(),
            metrics: %{optional(atom()) => map()},
            rows: %{optional(String.t()) => map()},
            split: :test | :train | :validation
          }
  end

  internal(Tune.Dataset)

  public_api Tune.Demo do
    @spec new(Tune.Signature.t(), map() | t()) :: {:error, Exception.t()} | {:ok, t()}
    @spec new_list(Tune.Signature.t(), list()) :: {:error, Exception.t()} | {:ok, [t()]}
    @struct inputs: :required, outputs: :required
    @type t() :: %Tune.Demo{inputs: map(), outputs: map()}
  end

  public_api Tune.Ensemble do
    @function new: 1
    @spec majority([map()]) :: map()
    @spec new([Tune.Program.t()], keyword()) :: {:error, Exception.t()} | {:ok, t()}
    @struct members: :required, reducer: :required
    @type t() :: %Tune.Ensemble{
            members: [Tune.Program.t()],
            reducer: ([map()] -> term()) | :majority
          }
  end

  public_api Tune.Evaluation do
    @function start: 2
    @spec start(GenServer.server(), Tune.t(), :test | :train | :validation) :: Task.t()
    @spec summary(t(), atom()) :: Tune.Score.Summary.t() | nil
    @struct calls: :optional,
            complete?: :optional,
            eligible?: :optional,
            metadata: :optional,
            observations: :optional,
            selected_score: :optional,
            stop_reason: :optional,
            summaries: :optional,
            usage: :optional
    @type t() :: %Tune.Evaluation{
            calls: %{optional(atom()) => non_neg_integer()},
            complete?: boolean(),
            eligible?: boolean(),
            metadata: map(),
            observations: [Tune.Observation.t()],
            selected_score: nil | number(),
            stop_reason:
              :cancelled
              | :case_limit
              | :completed
              | :deadline
              | :lost_accounting
              | :model_call_limit,
            summaries: %{optional(atom()) => Tune.Score.Summary.t()},
            usage: %{
              input: non_neg_integer(),
              output: non_neg_integer(),
              total: non_neg_integer()
            }
          }
  end

  internal(Tune.Evaluator)

  public_api Tune.Execution do
    @function call_program: 3
    @spec call_program(t(), term(), map(), keyword()) :: {:error, term(), t()} | {:ok, map(), t()}
    @spec has_role?(t(), role()) :: boolean()
    @spec predict(t(), String.t(), map()) :: {:error, term(), t()} | {:ok, map(), t()}
    @spec remaining_calls(t()) :: nil | non_neg_integer()
    @spec remaining_ms(t()) :: nil | non_neg_integer()
    @spec roles() :: [role()]
    @spec steps(t()) :: [Tune.Step.t()]
    @spec total_calls(t()) :: non_neg_integer()
    @spec value(t(), String.t()) :: {:error, Exception.t()} | {:ok, term()}
    @struct deadline: :optional,
            journal: :required,
            max_model_calls: :optional,
            max_steps: :optional,
            models: :required,
            parameters: :required,
            role: :required,
            scope: :optional
    @type role() :: :proposal | :target | :teacher
    @type t() :: %Tune.Execution{
            deadline: integer() | nil,
            journal: :ets.tid(),
            max_model_calls: nil | non_neg_integer(),
            max_steps: pos_integer(),
            models: %{optional(role()) => Tune.ModelConfig.t()},
            parameters: %{required(String.t()) => Tune.Parameter.t() | Tune.Predictor.t()},
            role: role(),
            scope: [String.t()]
          }
  end

  public_api Tune.Field do
    @spec check_schema(term(), String.t()) :: :ok | {:error, Exception.t()}
    @spec json_schema(Zoi.schema() | t()) :: map()
    @spec new(spec()) :: {:error, Exception.t()} | {:ok, t()}
    @spec nullable?(Zoi.schema()) :: boolean()
    @spec text_valued?(Zoi.schema()) :: boolean()
    @struct description: :optional, name: :required, schema: :required
    @type spec() ::
            t()
            | {String.t() | atom(), Zoi.schema(), keyword()}
            | {String.t() | atom(), Zoi.schema()}
    @type t() :: %Tune.Field{
            description: String.t() | nil,
            name: String.t(),
            schema: Zoi.schema()
          }
  end

  internal(Tune.Input)

  internal(Tune.JSON)

  public_api Tune.KNN do
    @spec new(Tune.Program.t(), keyword()) :: {:error, Exception.t()} | {:ok, t()}
    @spec pool_schema(Tune.Signature.t()) :: Zoi.schema()
    @struct inner: :required,
            k: :required,
            max_bootstrapped_demos: :optional,
            max_labeled_demos: :optional,
            pool: :required,
            vectorizer: :optional
    @type t() :: %Tune.KNN{
            inner: term(),
            k: term(),
            max_bootstrapped_demos: term(),
            max_labeled_demos: term(),
            pool: term(),
            vectorizer: term()
          }
  end

  internal(Tune.Limits)

  public_api Tune.ModelConfig do
    @function request_options: 2
    @spec describe(t()) :: map()
    @spec new(keyword() | t()) :: {:error, Exception.t()} | {:ok, t()}
    @spec request_options(t(), ReqLLM.Output.t(), nil | non_neg_integer()) :: keyword()
    @struct adapter: :required,
            adapter_options: :required,
            model: :required,
            model_id: :required,
            request_options: :required
    @type t() :: %Tune.ModelConfig{
            adapter: module(),
            adapter_options: keyword(),
            model: term(),
            model_id: String.t(),
            request_options: keyword()
          }
  end

  public_api Tune.Observation do
    @struct calls: :optional,
            eligible?: :optional,
            error: :optional,
            feedback: :optional,
            id: :optional,
            metadata: :optional,
            output: :optional,
            prediction: :optional,
            score_errors: :optional,
            scores: :optional,
            status: :optional
    @type status() :: :error | :interrupted | :ok | :skipped
    @type t() :: %Tune.Observation{
            calls: map(),
            eligible?: boolean(),
            error: term(),
            feedback: %{optional(atom()) => String.t() | nil},
            id: String.t() | nil,
            metadata: map(),
            output: term(),
            prediction: Tune.Prediction.t() | nil,
            score_errors: map(),
            scores: %{optional(atom()) => number()},
            status: status()
          }
  end

  public_api Tune.Parameter do
    @spec new(keyword()) :: {:error, Exception.t()} | {:ok, t()}
    @spec put_value(t(), term()) :: {:error, Exception.t()} | {:ok, t()}
    @spec validate(Zoi.schema(), term()) :: {:error, Exception.t()} | {:ok, term()}
    @struct description: :optional, schema: :required, value: :required
    @type t() :: %Tune.Parameter{
            description: String.t() | nil,
            schema: Zoi.schema(),
            value: term()
          }
  end

  internal(Tune.Pipeline.Compiler)

  internal(Tune.Pipeline.Verification)

  public_api Tune.Prediction do
    @spec step_usage(t()) :: [map() | nil]
    @spec token_totals(t()) :: %{
            input: non_neg_integer(),
            output: non_neg_integer(),
            total: non_neg_integer()
          }
    @spec total_calls(t()) :: non_neg_integer()
    @struct calls: :optional,
            failures: :optional,
            metadata: :optional,
            output: :optional,
            steps: :optional,
            usage: :optional
    @type failure() :: %{name: String.t(), role: atom(), error: term()}
    @type t() :: %Tune.Prediction{
            calls: %{optional(atom()) => non_neg_integer()},
            failures: [failure()],
            metadata: map(),
            output: term(),
            steps: [Tune.Step.t()],
            usage: %{
              input: non_neg_integer(),
              output: non_neg_integer(),
              total: non_neg_integer()
            }
          }
  end

  public_api Tune.Predictor do
    @function call: 3
    @spec call(t(), map(), Tune.ModelConfig.t(), nil | non_neg_integer()) ::
            {:error, Exception.t() | term()} | {:ok, Tune.Step.t()}
    @spec finish(Tune.Prepared.t(), ReqLLM.Response.t()) ::
            {:error, Exception.t()} | {:ok, Tune.Step.t()}
    @spec new(keyword()) :: {:error, Exception.t()} | {:ok, t()}
    @spec prepare(t(), map(), Tune.ModelConfig.t()) ::
            {:error, Exception.t()} | {:ok, Tune.Prepared.t()}
    @spec put_demos(t(), list()) :: {:error, Exception.t()} | {:ok, t()}
    @spec put_instructions(t(), String.t()) :: {:error, Exception.t()} | {:ok, t()}
    @struct demos: :optional, signature: :required
    @type t() :: %Tune.Predictor{demos: [Tune.Demo.t()], signature: Tune.Signature.t()}
  end

  public_api Tune.Prepared do
    @struct adapter: :required,
            adapter_options: :required,
            context: :required,
            demos: :required,
            inputs: :required,
            output: :required,
            signature: :required
    @type t() :: %Tune.Prepared{
            adapter: module(),
            adapter_options: keyword(),
            context: ReqLLM.Context.t(),
            demos: [Tune.Demo.t()],
            inputs: map(),
            output: ReqLLM.Output.t(),
            signature: Tune.Signature.t()
          }
  end

  internal(Tune.Replay)

  public_api Tune.Result do
    @struct baseline: :optional,
            best: :optional,
            calls: :optional,
            complete?: :optional,
            history: :optional,
            metadata: :optional,
            parameters: :optional,
            stop_reason: :optional,
            usage: :optional,
            value: :optional
    @type t() :: %Tune.Result{
            baseline: Tune.Evaluation.t() | nil,
            best: Tune.Candidate.t() | nil,
            calls: map(),
            complete?: boolean(),
            history: [Tune.Candidate.t()],
            metadata: map(),
            parameters: map(),
            stop_reason: atom() | nil,
            usage: map(),
            value: term()
          }
  end

  internal(Tune.RunLimits)

  public_api Tune.Runtime do
    @spec run(Tune.Program.t(), map(), keyword()) ::
            {:error, Exception.t()} | {:ok, Tune.Prediction.t()}
  end

  internal(Tune.Runtime.Target)

  public_api Tune.Score do
    @callback model_calls?(struct()) :: boolean()
    @callback score(struct(), Tune.Case.t(), term()) ::
                map()
                | number()
                | {:error, term(), map()}
                | {:error, term()}
                | {:ok, map() | number()}
    @optional_callbacks model_calls?: 1
    @struct argument: :optional,
            direction: :optional,
            failure_score: :optional,
            metric: :required,
            name: :required,
            range: :optional
    @type t() :: %Tune.Score{
            argument: :output | :prediction,
            direction: :maximize | :minimize,
            failure_score: nil | number(),
            metric: function() | module() | struct(),
            name: atom(),
            range: nil | {number(), number()}
          }
  end

  internal(Tune.Score.Judge)

  internal(Tune.Score.Mean)

  internal(Tune.Score.Selector)

  public_api Tune.Score.Summary do
    @struct count: :optional,
            coverage: :optional,
            direction: :required,
            max: :optional,
            mean: :optional,
            min: :optional,
            name: :required
    @type t() :: %Tune.Score.Summary{
            count: non_neg_integer(),
            coverage: float(),
            direction: :maximize | :minimize,
            max: nil | number(),
            mean: nil | number(),
            min: nil | number(),
            name: atom()
          }
  end

  public_api Tune.Scores.Answer do
    @struct metric: :optional
    @type t() :: %Tune.Scores.Answer{metric: :exact | :f1}
  end

  public_api Tune.Scores.Check do
    @struct kind: :required, path: :optional, value: :required
    @type t() :: %Tune.Scores.Check{
            kind: atom(),
            path: [String.t() | non_neg_integer()],
            value: term()
          }
  end

  public_api Tune.Scores.Claims do
    @spec new(atom(), keyword()) :: {:error, Exception.t()} | {:ok, t()}
    @struct concurrency: :optional,
            contexts: :optional,
            judge: :required,
            metric: :required,
            timeout: :optional
    @type t() :: %Tune.Scores.Claims{
            concurrency: pos_integer(),
            contexts: :input | :output,
            judge: struct(),
            metric: atom(),
            timeout: pos_integer()
          }
  end

  public_api Tune.Scores.Classification do
    @spec report(list()) :: {:error, Exception.t()} | {:ok, map()}
    @struct []
    @type t() :: %Tune.Scores.Classification{}
  end

  public_api Tune.Scores.ContextPrecision do
    @spec new(keyword()) :: {:error, Exception.t()} | {:ok, t()}
    @struct concurrency: :optional, contexts: :optional, judge: :required, timeout: :optional
    @type t() :: %Tune.Scores.ContextPrecision{
            concurrency: pos_integer(),
            contexts: :input | :output,
            judge: struct(),
            timeout: pos_integer()
          }
  end

  public_api Tune.Scores.Faithfulness do
    @spec new(keyword()) :: {:error, Exception.t()} | {:ok, t()}
    @struct concurrency: :optional, contexts: :optional, judge: :required, timeout: :optional
    @type t() :: %Tune.Scores.Faithfulness{
            concurrency: pos_integer(),
            contexts: :input | :output,
            judge: struct(),
            timeout: pos_integer()
          }
  end

  public_api Tune.Scores.Retrieval do
    @struct k: :required, metric: :required
    @type t() :: %Tune.Scores.Retrieval{
            k: pos_integer(),
            metric: :ndcg | :precision | :recall | :reciprocal_rank
          }
  end

  public_api Tune.Scores.Rubric do
    @spec new(atom(), keyword()) :: {:error, Exception.t()} | {:ok, t()}
    @struct concurrency: :optional,
            criteria: :optional,
            judge: :required,
            kind: :required,
            range: :optional,
            timeout: :optional
    @type t() :: %Tune.Scores.Rubric{
            concurrency: pos_integer(),
            criteria: term(),
            judge: struct(),
            kind: atom(),
            range: {number(), number()},
            timeout: pos_integer()
          }
  end

  public_api Tune.Scores.Semantic do
    @spec new(atom(), keyword()) :: {:error, Exception.t()} | {:ok, t()}
    @struct embedding: :required, generator: :optional, metric: :required, questions: :optional
    @type t() :: %Tune.Scores.Semantic{
            embedding: map(),
            generator: map() | nil,
            metric: :relevancy | :similarity,
            questions: 1..5
          }
  end

  public_api Tune.Scores.TaskSuccess do
    @spec new(keyword()) :: {:error, Exception.t()} | {:ok, t()}
    @struct concurrency: :optional, judge: :required, timeout: :optional
    @type t() :: %Tune.Scores.TaskSuccess{
            concurrency: pos_integer(),
            judge: struct(),
            timeout: pos_integer()
          }
  end

  public_api Tune.Scores.ToolCalls do
    @struct arguments: :optional, metric: :optional, ordered: :optional
    @type t() :: %Tune.Scores.ToolCalls{
            arguments: boolean(),
            metric: :accuracy | :f1,
            ordered: boolean()
          }
  end

  public_api Tune.Scores.ToolSuccess do
    @struct []
    @type t() :: %Tune.Scores.ToolSuccess{}
  end

  public_api Tune.Scores.ToolUseCorrectness do
    @struct []
    @type t() :: %Tune.Scores.ToolUseCorrectness{}
  end

  internal(Tune.Search.Generic)

  internal(Tune.Search.Genetic)

  internal(Tune.Search.Grid)

  internal(Tune.Search.HostGEPA)

  internal(Tune.Search.Program)

  public_api Tune.Search.Program.Context do
    @function consider: 3
    @function limit_error: 0
    @function propose: 3
    @function result: 3
    @spec best(t()) :: {:error, Exception.t(), t()} | {:ok, Tune.Program.t(), t()}
    @spec budget(t()) :: nil | non_neg_integer()
    @spec consider(t(), Tune.Program.t(), Tune.Evaluation.t() | nil, map()) :: {String.t(), t()}
    @spec evaluate(t(), Tune.Program.t(), [Tune.Case.t()]) :: {Tune.Evaluation.t(), t()}
    @spec evaluate_validation(t(), Tune.Program.t()) :: {Tune.Evaluation.t(), t()}
    @spec evaluation_exhausted?(t()) :: boolean()
    @spec exhausted?(t()) :: boolean()
    @spec incumbent(t()) :: Tune.Candidate.t() | nil
    @spec limit_error(atom()) :: Exception.t()
    @spec max_model_calls(t()) :: nil | non_neg_integer()
    @spec new(keyword()) :: t()
    @spec note(t(), atom(), term()) :: t()
    @spec notes(t()) :: map()
    @spec propose(t(), Tune.Predictor.t(), map(), atom()) ::
            {{:error, term()} | {:ok, map()}, t()}
    @spec random(t()) :: {float(), t()}
    @spec result(t(), term(), map(), keyword()) :: Tune.Result.t()
    @spec run(t(), Tune.Program.t(), map(), atom()) ::
            {{:error, term()} | {:ok, Tune.Prediction.t()}, t()}
    @spec sample(t(), list(), non_neg_integer()) :: {list(), t()}
    @spec score(t(), Tune.Case.t(), Tune.Prediction.t()) ::
            {{:error, term()} | {:ok, %{score: number(), feedback: String.t() | nil}}, t()}
    @spec seed(t()) :: term()
    @spec shuffle(t(), list()) :: {list(), t()}
    @spec stop(t(), atom()) :: t()
    @spec stop_reason(t()) :: atom() | nil
    @spec uniform(t(), pos_integer()) :: {non_neg_integer(), t()}
    @struct failure_score: :optional,
            host: :optional,
            optimizer: :optional,
            run_options: :optional,
            scores: :optional,
            selector: :optional,
            study: :optional,
            train: :optional,
            validation: :optional
    @type t() :: %Tune.Search.Program.Context{
            failure_score: term(),
            host: term(),
            optimizer: term(),
            run_options: term(),
            scores: term(),
            selector: term(),
            study: term(),
            train: term(),
            validation: term()
          }
  end

  internal(Tune.Search.Program.Registry)

  public_api Tune.Search.ProgramStrategy do
    @callback compile(config :: term(), Tune.Program.t(), Tune.Search.Program.Context.t()) ::
                {:error, term(), Tune.Search.Program.Context.t()}
                | {:ok, Tune.Program.t(), Tune.Search.Program.Context.t()}
    @callback init(keyword()) :: {:error, Exception.t()} | {:ok, term()}
    @callback requirements(config :: term()) :: requirements()
    @type requirements() :: %{
            :datasets => [:train | :validation],
            :roles => [:proposal | :teacher],
            :model_calls? => boolean(),
            optional(:metric?) => boolean()
          }
  end

  public_api Tune.Search.Study do
    @function limit_reason: 1
    @function new: 0
    @function record: 4
    @function result: 3
    @spec account_evaluation(t(), Tune.Evaluation.t()) :: t()
    @spec account_score(t(), Tune.Evaluation.t()) :: t()
    @spec emit(t(), map()) :: :ok
    @spec evaluation_limits(t()) :: map()
    @spec exhausted?(t()) :: boolean()
    @spec incumbent(t()) :: Tune.Candidate.t() | nil
    @spec limit_reason(t(), :callback | :managed) :: atom() | nil
    @spec new(keyword()) :: t()
    @spec note(t(), atom(), term()) :: t()
    @spec notes(t()) :: map()
    @spec random(t()) :: {float(), t()}
    @spec random(t(), (term() -> {term(), term()})) :: {term(), t()}
    @spec record(t(), term(), map(), Tune.Evaluation.t() | nil, map()) ::
            {Tune.Candidate.t(), t()}
    @spec remaining_deadline(t()) :: nil | non_neg_integer()
    @spec remaining_evaluations(t()) :: nil | non_neg_integer()
    @spec remaining_model_calls(t()) :: nil | non_neg_integer()
    @spec result(t(), term(), map(), keyword()) :: Tune.Result.t()
    @spec sample(t(), list(), non_neg_integer()) :: {list(), t()}
    @spec shuffle(t(), list()) :: {list(), t()}
    @spec stop(t(), atom()) :: t()
    @spec stop_reason(t()) :: atom() | nil
    @spec uniform(t(), pos_integer()) :: {non_neg_integer(), t()}
    @struct best: :optional,
            budget: :optional,
            calls: :optional,
            candidates: :optional,
            evaluations: :optional,
            expires_at: :optional,
            limits: :optional,
            max_model_calls: :optional,
            metadata: :optional,
            next_id: :optional,
            notes: :optional,
            rand: :optional,
            seed: :optional,
            stop_reason: :optional,
            successful_models: :optional,
            usage: :optional
    @type t() :: %Tune.Search.Study{
            best: term(),
            budget: term(),
            calls: term(),
            candidates: term(),
            evaluations: term(),
            expires_at: term(),
            limits: term(),
            max_model_calls: term(),
            metadata: term(),
            next_id: term(),
            notes: term(),
            rand: term(),
            seed: term(),
            stop_reason: term(),
            successful_models: term(),
            usage: term()
          }
  end

  public_api Tune.Signature do
    @spec input_names(t()) :: [String.t()]
    @spec new(keyword() | map()) :: {:error, Exception.t()} | {:ok, t()}
    @spec normalize_inputs(t(), map()) :: {:error, Exception.t()} | {:ok, map()}
    @spec output_names(t()) :: [String.t()]
    @spec put_instructions(t(), String.t()) :: {:error, Exception.t()} | {:ok, t()}
    @spec validate_outputs(t(), map()) :: {:error, [Zoi.Error.t()]} | {:ok, map()}
    @struct input_schema: :required,
            inputs: :required,
            instructions: :required,
            output_schema: :required,
            outputs: :required
    @type t() :: %Tune.Signature{
            input_schema: Zoi.schema(),
            inputs: [Tune.Field.t()],
            instructions: String.t(),
            output_schema: Zoi.schema(),
            outputs: [Tune.Field.t()]
          }
  end

  public_api Tune.Space do
    @callback crossover(struct(), term(), term(), random_state()) :: {term(), random_state()}
    @callback mutate(struct(), term(), random_state()) :: {term(), random_state()}
    @callback sample(struct(), random_state()) :: {term(), random_state()}
    @callback valid?(struct(), term()) :: boolean()
    @spec new(term()) :: {:error, Exception.t()} | {:ok, struct()}
    @type random_state() :: :rand.state()
  end

  public_api Tune.Space.Choice do
    @spec new(list()) :: {:error, Exception.t()} | {:ok, t()}
    @struct values: :required
    @type t() :: %Tune.Space.Choice{values: [term()]}
  end

  public_api Tune.Space.Float do
    @spec new(number(), number(), boolean()) :: {:error, Exception.t()} | {:ok, t()}
    @struct log?: :required, max: :required, min: :required
    @type t() :: %Tune.Space.Float{log?: boolean(), max: float(), min: float()}
  end

  public_api Tune.Space.Integer do
    @spec new(integer(), integer(), integer()) :: {:error, Exception.t()} | {:ok, t()}
    @struct max: :required, min: :required, step: :required
    @type t() :: %Tune.Space.Integer{max: integer(), min: integer(), step: pos_integer()}
  end

  public_api Tune.Space.Subset do
    @spec new(list(), non_neg_integer(), non_neg_integer()) ::
            {:error, Exception.t()} | {:ok, t()}
    @struct max: :required, min: :required, values: :required
    @type t() :: %Tune.Space.Subset{
            max: non_neg_integer(),
            min: non_neg_integer(),
            values: [term()]
          }
  end

  public_api Tune.Space.Text do
    @spec new(keyword()) :: {:error, Exception.t()} | {:ok, t()}
    @struct alphabet: :required, max_length: :required, min_length: :required
    @type t() :: %Tune.Space.Text{
            alphabet: [String.t()],
            max_length: non_neg_integer(),
            min_length: non_neg_integer()
          }
  end

  public_api Tune.Step do
    @struct inputs: :required,
            name: :required,
            outputs: :required,
            response: :required,
            role: :optional,
            signature: :required
    @type t() :: %Tune.Step{
            inputs: map(),
            name: String.t() | nil,
            outputs: map(),
            response: ReqLLM.Response.t(),
            role: atom() | nil,
            signature: Tune.Signature.t()
          }
  end

  public_api Tune.Suite do
    @function load: 1
    @function run: 2
    @spec compare(map(), map()) :: {:error, term()} | {:ok, map()}
    @spec run(list(), term(), keyword()) :: {:error, term()} | {:ok, map()}
  end

  public_api Tune.Suite.Cases do
    @spec load(Path.t()) :: {:error, term()} | {:ok, list()}
  end

  internal(Tune.Suite.Report)

  public_api Tune.UI do
    @function start: 0
    @spec start(keyword()) :: {:error, term()} | {:ok, pid()}
  end

  public_api Tune.Verification do
    @struct calls: :required,
            search: :required,
            selected: :required,
            test: :required,
            validation: :required,
            value: :required
    @type t() :: %Tune.Verification{
            calls: map(),
            search: Tune.Result.t(),
            selected: :candidate | :baseline,
            test: Tune.Evaluation.t(),
            validation: Tune.Comparison.t(),
            value: term()
          }
  end

  internal(Tune.UI.ArtifactController)

  internal(Tune.UI.ArtifactLive.Index)

  internal(Tune.UI.AssetController)

  internal(Tune.UI.Components)

  internal(Tune.UI.DashboardLive)

  internal(Tune.UI.DatasetLive)

  internal(Tune.UI.Evidence)

  internal(Tune.UI.Examples)

  internal(Tune.UI.Examples.Support)

  internal(Tune.UI.Inspection)

  internal(Tune.UI.Layout)

  public_api Tune.UI.Recipe do
    @callback build(Tune.UI.Study.t()) :: {:error, term()} | {:ok, Tune.t()}
    @callback default_config() :: map()
    @callback description() :: String.t()
    @callback id() :: String.t()
    @callback label() :: String.t()
    @callback normalize_config(map()) :: {:error, Exception.t()} | {:ok, map()}
    @callback normalize_data(map()) :: {:error, Exception.t()} | {:ok, map()}
    @callback preview_input(Tune.UI.Study.t()) :: {:error, term()} | {:ok, term()}
    @optional_callbacks normalize_config: 1
    @optional_callbacks normalize_data: 1
  end

  internal(Tune.UI.RecipeInput)

  public_api Tune.UI.Recipes.AgentTraces do
  end

  public_api Tune.UI.Recipes.Routing do
    @spec route(map(), number()) :: String.t()
  end

  public_api Tune.UI.Recipes.SavedResponses do
    @spec local?(map()) :: boolean()
  end

  public_api Tune.UI.Recipes.StructuredPrompt do
    @spec strategies() :: [String.t()]
  end

  public_api Tune.UI.Registry do
    @spec all() :: [module()]
    @spec fetch(String.t()) :: {:error, Exception.t()} | {:ok, module()}
  end

  public_api Tune.UI.Router do
    @function browser: 2
    @function call: 2
    @function formatted_routes: 1
    @function init: 1
    @function verified_route?: 2
  end

  internal(Tune.UI.Router.Helpers)

  public_api Tune.UI.Run do
    @struct artifact: :optional,
            cancel_requested?: :optional,
            error: :optional,
            evidence: :optional,
            finished_at: :optional,
            id: :required,
            inserted_at: :required,
            mode: :required,
            progress: :optional,
            result: :optional,
            source_run_id: :optional,
            started_at: :optional,
            status: :required,
            study_id: :required,
            study_snapshot: :optional
    @type t() :: %Tune.UI.Run{
            artifact: Tune.Artifact.t() | nil,
            cancel_requested?: boolean(),
            error: term(),
            evidence: map() | nil,
            finished_at: DateTime.t() | nil,
            id: String.t(),
            inserted_at: DateTime.t(),
            mode: :compare | :evaluate | :tune | :verify,
            progress: map(),
            result:
              %{:selected => :baseline | :candidate, optional(atom()) => term()}
              | Tune.Comparison.t()
              | Tune.Evaluation.t()
              | Tune.Result.t()
              | nil,
            source_run_id: String.t() | nil,
            started_at: DateTime.t() | nil,
            status: :cancelled | :completed | :failed | :partial | :queued | :running,
            study_id: String.t(),
            study_snapshot: Tune.UI.Study.t() | nil
          }
  end

  internal(Tune.UI.RunLive.Compare)

  internal(Tune.UI.RunLive.Index)

  internal(Tune.UI.RunLive.Pane)

  internal(Tune.UI.RunLive.Rows)

  internal(Tune.UI.RunLive.Show)

  internal(Tune.UI.Runner)

  internal(Tune.UI.SettingsLive)

  internal(Tune.UI.Store)

  public_api Tune.UI.Study do
    @struct config: :optional,
            data: :optional,
            id: :required,
            inserted_at: :optional,
            name: :required,
            recipe: :required,
            updated_at: :optional
    @type t() :: %Tune.UI.Study{
            config: map(),
            data: %{optional(:test | :train | :validation) => [term()]},
            id: String.t(),
            inserted_at: DateTime.t(),
            name: String.t(),
            recipe: String.t(),
            updated_at: DateTime.t()
          }
  end

  internal(Tune.UI.StudyLive.Data)

  internal(Tune.UI.StudyLive.Index)

  internal(Tune.UI.StudyLive.Metrics)

  internal(Tune.UI.StudyLive.New)

  internal(Tune.UI.StudyLive.Preview)

  internal(Tune.UI.StudyLive.Run)

  internal(Tune.UI.StudyLive.Settings)

  internal(Tune.UI.StudyLive.Show)

  internal(Tune.UI.TargetForm)

  internal(Tune.UI.Web)
end
