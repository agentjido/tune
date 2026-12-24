defmodule Tune.Examples.Support.PairedEvidence do
  @moduledoc "Check the planned cases and the available scores before using a paired mean."

  def source(test, expected) do
    pairs = Map.new(test.metrics, fn {name, metric} -> {name, metric.paired_count} end)

    complete =
      test.split == :test and test.complete? and test.case_ids == expected and
        Enum.all?(pairs, fn {_, count} -> count == length(expected) end) and
        Enum.all?(test.challenger.observations, &(&1.status == :ok))

    %{
      status: if(complete, do: :complete, else: :partial),
      expected: expected,
      case_ids: test.case_ids,
      paired: pairs
    }
  end

  def plumbline? do
    available = Code.ensure_loaded?(Plumbline) and function_exported?(Plumbline, :assess, 2)

    if System.get_env("TUNE_PLUMBLINE_PATH") && not available do
      raise "TUNE_PLUMBLINE_PATH requires Elixir 1.20 and a checkout with Plumbline.assess/2"
    end

    available
  end
end
