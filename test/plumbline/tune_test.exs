defmodule Plumbline.TuneTest do
  use Plumbline.APICase, async: true

  public_api Tune do
    @struct [
      cancel: :optional,
      data: :optional,
      limits: :optional,
      metadata: :optional,
      models: :optional,
      on_progress: :optional,
      runner: :optional,
      scores: :optional,
      selector: :optional,
      strategy: :optional,
      target: :required,
      variations: :optional
    ]
    @type t() :: %Tune{
            cancel: (-> boolean()) | nil,
            data: map(),
            limits: map(),
            metadata: map(),
            models: map(),
            on_progress: (map() -> term()) | nil,
            runner: function() | :replay | nil,
            scores: [map()],
            selector: term(),
            strategy: term(),
            target: term(),
            variations: map()
          }
    @spec compare(t(), Tune.Result.t() | Tune.Artifact.t(), keyword()) ::
            {:ok, Tune.Comparison.t()} | {:error, Exception.t()}
    @spec data(t(), keyword() | map()) :: t()
    @spec dump(Tune.Result.t()) :: {:ok, Tune.Artifact.t()} | {:error, Exception.t()}
    @spec dump_verified(verification()) ::
            {:ok, Tune.Artifact.t()} | :keep_baseline | {:error, Exception.t()}
    @function evaluate: 1
    @spec evaluate(t(), :train | :validation | :test) ::
            {:ok, Tune.Evaluation.t()} | {:error, Exception.t()}
    @spec limit(t(), keyword() | map()) :: t()
    @spec load(Tune.Artifact.t(), term()) :: {:ok, term()} | {:error, Exception.t()}
    @function new: 1
    @spec new(term(), keyword()) :: t()
    @spec preview(t(), map() | {String.t(), map()}) ::
            {:ok, Tune.Prepared.t()} | {:error, Exception.t()}
    @function replay: 1
    @spec replay(Enumerable.t() | (-> Enumerable.t()), keyword()) :: t()
    @function score: 3
    @spec score(t(), atom(), function() | module() | struct(), keyword()) :: t()
    @function search: 2
    @spec search(t(), atom() | module(), keyword()) :: t()
    @spec select(t(), atom() | [{:weighted, [{atom(), number()}]}]) :: t()
    @spec tune(t()) :: {:ok, Tune.Result.t()} | {:error, Exception.t()}
    @spec vary(t(), keyword() | map()) :: t()
    @spec verify(t()) :: {:ok, verification()} | {:error, Exception.t()}
    @type verification() :: %{
            selected: :candidate | :baseline,
            value: term(),
            search: Tune.Result.t(),
            validation: Tune.Comparison.t(),
            test: Tune.Evaluation.t(),
            calls: map()
          }
  end
end
