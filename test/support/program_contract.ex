defmodule Tune.Contracts.ProgramContract do
  @moduledoc "Simulates valid and invalid host callback implementations for contract tests."

  @behaviour Tune.Program
  defstruct [:signature, :parameters, :invoke, write: :apply]

  def signature(program), do: program.signature
  def parameters(program), do: program.parameters
  def put_parameters(%{write: :ignore} = program, _values), do: program
  def put_parameters(%{write: :wrong_type}, _values), do: :invalid
  def put_parameters(%{write: :corrupt} = program, _values), do: %{program | parameters: []}
  def put_parameters(program, values), do: %{program | parameters: values}
  def call(%{invoke: nil}, _inputs, execution), do: {:ok, %{}, execution}
  def call(%{invoke: invoke}, inputs, execution), do: invoke.(inputs, execution)
end
