if Version.match?(System.version(), "~> 1.20") do
  defmodule Plumbline.Tune.ProgramTest do
    use Plumbline.APICase, async: true

    public_api Tune.Program do
      @type parameters() :: %{required(String.t()) => Tune.Predictor.t() | Tune.Parameter.t()}
      @type t() :: Tune.Predictor.t() | struct()
      @spec parameters(t()) :: {:ok, parameters()} | {:error, Exception.t()}
      @spec replace_parameters(t(), parameters()) :: {:ok, t()} | {:error, Exception.t()}
      @spec same_fields?(Tune.Signature.t(), Tune.Signature.t()) :: boolean()
      @spec signature(t()) :: {:ok, Tune.Signature.t()} | {:error, Exception.t()}
      @callback call(program :: struct(), inputs :: map(), Tune.Execution.t()) ::
                  {:ok, map(), Tune.Execution.t()} | {:error, term(), Tune.Execution.t()}
      @callback parameters(program :: struct()) :: parameters()
      @callback put_parameters(program :: struct(), parameters()) :: struct()
      @callback signature(program :: struct()) :: Tune.Signature.t()
    end
  end
end
