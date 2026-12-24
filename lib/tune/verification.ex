defmodule Tune.Verification do
  @moduledoc """
  The report returned by `Tune.verify/1`.

  It holds the search `Tune.Result`, the validation `Tune.Comparison`, and the
  test `Tune.Evaluation` of the selected value. `:selected` is `:candidate` or
  `:baseline`, `:value` is the selected value, and `:calls` counts model calls
  by role. Pass the report unchanged to `Tune.dump_verified/1`.
  """

  @enforce_keys [:selected, :value, :search, :validation, :test, :calls]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          selected: :candidate | :baseline,
          value: term(),
          search: Tune.Result.t(),
          validation: Tune.Comparison.t(),
          test: Tune.Evaluation.t(),
          calls: map()
        }
end
