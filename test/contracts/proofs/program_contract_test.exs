defmodule Tune.Contracts.ProgramContractTest do
  use ExUnit.Case, async: true

  alias Tune.Contracts.ProgramContract
  alias Tune.Error
  alias Tune.Predictor
  alias Tune.Program

  setup do
    assert {:ok, predictor} =
             Predictor.new(
               signature: [
                 inputs: [question: Zoi.string()],
                 outputs: [answer: Zoi.string()]
               ]
             )

    %{predictor: predictor}
  end

  @tag obligation: "tune.program.I1", requirement: "tune.program.I1"
  test "program callback contract errors identify invalid declarations and failed writes", %{
    predictor: predictor
  } do
    program = %ProgramContract{
      signature: predictor.signature,
      parameters: %{"root" => predictor}
    }

    assert {:error, %Error.Execution.Callback{message: message}} =
             Program.signature(%{program | signature: :bad})

    assert message =~ "return a Signature"
    assert {:error, %Error.Execution.Callback{}} = Program.signature(:not_a_program)
    assert {:error, %Error.Execution.Callback{}} = Program.signature(~D[2026-01-01])
    assert {:error, %Error.Execution.Callback{}} = Program.parameters(:not_a_program)

    for {parameters, expected} <- [
          {[], "must return a map"},
          {%{root: predictor}, "invalid entry"}
        ] do
      assert {:error, %Error.Execution.Callback{message: message}} =
               Program.parameters(%{program | parameters: parameters})

      assert message =~ expected
    end

    assert {:ok, revised} = Predictor.put_instructions(predictor, "Use the revised wording.")

    for {mode, expected} <- [
          {:ignore, "did not apply every value"},
          {:corrupt, "must return a map"},
          {:wrong_type, "must return a"}
        ] do
      assert {:error, %Error.Execution.Callback{message: message}} =
               Program.replace_parameters(%{program | write: mode}, %{"root" => revised})

      assert message =~ expected
    end

    assert program.parameters == %{"root" => predictor}
  end
end
