defmodule Tune.Score.MeanTest do
  use ExUnit.Case, async: true

  alias Tune.Score.Mean

  test "an empty split has no mean and integer totals stay exact before division" do
    assert Mean.of([]) == nil
    assert Mean.of([9_007_199_254_740_992, 1, -9_007_199_254_740_992]) == 1 / 3
  end

  test "a finite mean survives sums outside the floating-point range" do
    assert Mean.of([1.0e308, 1.0e308]) == 1.0e308
    assert Mean.of([-1.0e308, -1.0e308]) == -1.0e308
    assert Mean.of([1.0e308, -1.0e308, 1.0e308, -1.0e308]) == 0.0
    assert_in_delta Mean.of([1.0e308, 1.0, 1.0e308, -1.0e308, -1.0e308]), 0.2, 1.0e-15
  end
end
