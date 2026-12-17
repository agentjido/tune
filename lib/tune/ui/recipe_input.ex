defmodule Tune.UI.RecipeInput do
  @moduledoc false

  alias Tune.Input

  @doc "Parses all data splits and stops on the first invalid row."
  @spec splits(map(), function()) :: {:ok, map()} | {:error, Exception.t()}
  def splits(data, parse) do
    Enum.reduce_while(data, {:ok, %{}}, fn {split, values}, {:ok, acc} ->
      case rows(values, split, parse) do
        {:ok, normalized} -> {:cont, {:ok, Map.put(acc, split, normalized)}}
        {:error, _} = error -> {:halt, error}
      end
    end)
  end

  @doc "Validates a split and reports the one-based position of an invalid row."
  @spec rows(Enumerable.t(), atom() | String.t(), function()) ::
          {:ok, list()} | {:error, Exception.t()}
  def rows(rows, split, parse) do
    rows
    |> Stream.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {row, index}, {:ok, acc} ->
      case parse.(row) do
        {:ok, value} ->
          {:cont, {:ok, [value | acc]}}

        {:error, error} ->
          {:halt, Input.invalid("#{split} row #{index}: #{Exception.message(error)}")}
      end
    end)
    |> case do
      {:ok, rows} -> {:ok, Enum.reverse(rows)}
      error -> error
    end
  end
end
