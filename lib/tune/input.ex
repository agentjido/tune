defmodule Tune.Input do
  @moduledoc false

  alias Tune.Error

  @doc "Copies the requested keys from a map with atom or string keys."
  @spec fields(map(), [atom()]) :: map()
  def fields(data, keys) do
    Enum.reduce(keys, %{}, fn key, fields ->
      case fetch(data, key) do
        {:ok, value} -> Map.put(fields, key, value)
        :error -> fields
      end
    end)
  end

  @doc "Looks up the atom key first and then its string form."
  @spec fetch(map(), atom()) :: {:ok, term()} | :error
  def fetch(data, key) do
    case Map.fetch(data, key) do
      :error -> Map.fetch(data, Atom.to_string(key))
      value -> value
    end
  end

  @doc "Parses a value and labels validation errors with the definition boundary."
  @spec definition(Zoi.schema(), term(), atom() | String.t()) ::
          {:ok, term()} | {:error, Exception.t()}
  def definition(schema, value, boundary) do
    case Zoi.parse(schema, value) do
      {:ok, parsed} -> {:ok, parsed}
      {:error, errors} -> invalid("#{boundary}: #{format(errors)}", errors)
    end
  end

  @doc "Applies the duplicate key policy and validates a keyword list."
  @spec options(Zoi.schema(), term(), atom() | String.t(), atom()) ::
          {:ok, keyword()} | {:error, Exception.t()}
  def options(schema, opts, boundary, duplicate_policy \\ :last) do
    if Keyword.keyword?(opts) do
      opts = if duplicate_policy == :first, do: Enum.uniq_by(opts, &elem(&1, 0)), else: opts

      case Zoi.parse(schema, opts) do
        {:ok, value} -> {:ok, value}
        {:error, [error | _]} -> option_error(field(error, boundary), error.message)
      end
    else
      option_error(boundary, "expected a keyword list")
    end
  end

  @doc "Joins validation errors for display."
  @spec format(list()) :: String.t()
  def format(errors), do: Enum.map_join(errors, "; ", &format_error/1)

  @doc "Builds a schema for atom keys paired with arbitrary values."
  @spec keyword_values() :: Zoi.schema()
  def keyword_values, do: Zoi.array(Zoi.tuple({Zoi.atom(), Zoi.any()}))

  @doc "Builds a schema for nonblank UTF-8 strings."
  @spec nonblank_string() :: Zoi.schema()
  def nonblank_string do
    Zoi.string() |> Zoi.refine({__MODULE__, :validate_nonblank, []})
  end

  @doc "Rejects invalid UTF-8 and whitespace-only strings."
  @spec validate_nonblank(String.t(), term()) :: :ok | {:error, String.t()}
  def validate_nonblank(text, _opts) do
    if String.valid?(text) and String.trim(text) != "",
      do: :ok,
      else: {:error, "must be non-blank UTF-8 text"}
  end

  @doc "Returns a definition error with optional details."
  @spec invalid(String.t(), term()) :: {:error, Exception.t()}
  def invalid(message, details \\ nil),
    do: {:error, Error.Invalid.Definition.exception(message: message, details: details)}

  defp format_error(%{path: [], message: message}), do: message

  defp format_error(%{path: path, message: message}),
    do: "#{Enum.map_join(path, ".", &path_segment/1)} #{message}"

  defp path_segment(key) when is_binary(key) or is_atom(key) or is_integer(key),
    do: to_string(key)

  defp path_segment(key), do: inspect(key)

  defp field(%{path: [key | _]}, _fallback), do: key
  defp field(%{issue: {_message, [key: key]}}, _fallback), do: key
  defp field(_error, fallback), do: fallback

  defp option_error(key, message),
    do: {:error, Error.Invalid.Option.exception(option: key, message: message)}
end
