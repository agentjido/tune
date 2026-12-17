defmodule Tune.Suite.Cases do
  @moduledoc "Read named JSON arrays or JSONL rows without evaluating dataset content."
  alias Tune.Case
  alias Tune.Input
  alias Tune.Score.Judge

  @schema Zoi.map(%{
            id: Input.nonblank_string(),
            input: Zoi.any(),
            expected: Zoi.any(),
            metadata: Zoi.map() |> Zoi.default(%{}),
            output: Zoi.any() |> Zoi.optional()
          })

  @doc "Reads a suite file and validates its cases with source locations."
  @spec load(Path.t()) :: {:ok, list()} | {:error, term()}
  def load(path) do
    with {:ok, body} <- File.read(path),
         {:ok, rows} <- decode(Path.extname(path), body, path) do
      validate(rows, path)
    else
      {:error, reason} when is_atom(reason) -> Judge.invalid("#{path} could not be read")
      error -> error
    end
  end

  defp decode(".jsonl", body, _) do
    rows =
      body
      |> String.split("\n")
      |> Enum.with_index(1)
      |> Enum.reject(fn {s, _} -> String.trim(s) == "" end)

    {:ok, Enum.map(rows, fn {s, i} -> {JSON.decode(s), "line #{i}"} end)}
  end

  defp decode(".json", body, path) do
    case JSON.decode(body) do
      {:ok, list} when is_list(list) ->
        {:ok, Enum.with_index(list, fn row, i -> {{:ok, row}, "index #{i}"} end)}

      _ ->
        Judge.invalid("#{path} expected a JSON array")
    end
  end

  defp decode(_, _, path), do: Judge.invalid("#{path} expected .json or .jsonl")

  @doc false
  @spec normalize(term()) :: {:ok, list()} | {:error, term()}
  def normalize(rows) when is_list(rows) do
    validate(Enum.with_index(rows, fn row, i -> {{:ok, row}, "index #{i}"} end), "suite")
  end

  def normalize(_), do: Judge.invalid("expected a list of cases")

  defp validate([], path), do: Judge.invalid("#{path} empty suite")

  defp validate(rows, path) do
    Enum.reduce_while(rows, {MapSet.new(), []}, fn {item, location}, {seen, acc} ->
      case parse(item, seen) do
        {:ok, row, key} ->
          {:cont, {MapSet.put(seen, key), [row | acc]}}

        :error ->
          {:halt,
           Judge.invalid("#{path} #{location} invalid case, checks or duplicate ID and trial")}
      end
    end)
    |> finish()
  end

  defp finish({:error, _} = error), do: error
  defp finish({_, rows}), do: {:ok, Enum.reverse(rows)}

  defp parse({:ok, raw}, seen) when is_map(raw) do
    with :ok <- Tune.AgentTrace.unambiguous(raw),
         {:ok, row} <-
           Zoi.parse(@schema, Input.fields(raw, [:id, :input, :output, :expected, :metadata])),
         true <- valid_checks?(checks(row)),
         trial when is_integer(trial) and trial > 0 <- Case.field(row.metadata, :trial, 1),
         key = {row.id, trial},
         false <- MapSet.member?(seen, key) do
      {:ok, row, key}
    else
      _ -> :error
    end
  end

  defp parse(_, _), do: :error

  @doc false
  @spec checks(term()) :: term()
  def checks(%{expected: expected}) when is_map(expected), do: Case.field(expected, :checks, %{})
  def checks(_), do: %{}

  defp valid_checks?(checks) when is_map(checks) do
    Enum.all?(checks, fn {name, n} -> is_number(n) and String.trim(to_string(name)) != "" end)
  end

  defp valid_checks?(_), do: false
end
