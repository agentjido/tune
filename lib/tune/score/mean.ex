defmodule Tune.Score.Mean do
  @moduledoc false

  @doc """
  Computes a mean in a fixed order for both ranking and comparison.

  Integer sums are exact. For floating-point scores, Neumaier compensation
  retains small contributions when large scores cancel each other. If
  the sum overflows, scale the values before computing the mean.
  """
  @spec of([number()]) :: float() | nil
  def of([]), do: nil

  def of(values) do
    count = length(values)

    if Enum.all?(values, &is_integer/1),
      do: Enum.sum(values) / count,
      else: float_mean(Enum.sort(values), count)
  end

  defp float_mean(ordered, count) do
    compensated_sum(ordered) / count
  rescue
    ArithmeticError ->
      scale = max(abs(hd(ordered)), abs(List.last(ordered)))
      scaled = Enum.map(ordered, &(&1 / scale))
      compensated_sum(scaled) / count * scale
  end

  defp compensated_sum(values) do
    {sum, correction} = Enum.reduce(values, {0, 0}, &add/2)
    sum + correction
  end

  defp add(value, {sum, correction}) do
    next = sum + value

    lost =
      if abs(sum) >= abs(value),
        do: sum - next + value,
        else: value - next + sum

    {next, correction + lost}
  end
end
