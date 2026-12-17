defmodule Tune.Artifact.Program do
  @moduledoc false

  alias Tune.CanonicalJSON
  alias Tune.Demo
  alias Tune.Error
  alias Tune.Field
  alias Tune.Input
  alias Tune.Parameter
  alias Tune.Predictor
  alias Tune.Signature

  @demo Zoi.map(%{"inputs" => Zoi.map(), "outputs" => Zoi.map()}, unrecognized_keys: :error)
  @predictor Zoi.map(
               %{
                 "kind" => Zoi.literal("predictor"),
                 "fingerprint" => Zoi.string(),
                 "instructions" => Zoi.string(),
                 "demos" => Zoi.array(@demo)
               },
               unrecognized_keys: :error
             )
  @value Zoi.map(
           %{"kind" => Zoi.literal("value"), "fingerprint" => Zoi.string(), "value" => Zoi.any()},
           unrecognized_keys: :error
         )
  @prose_keys [
    :description,
    :title,
    :examples,
    "description",
    "title",
    "examples",
    :"$schema",
    "$schema"
  ]

  @doc "Collects the program parameters that can be saved in an artifact."
  @spec project(Tune.Program.t()) :: {:ok, map()} | {:error, Exception.t()}
  def project(program) do
    with {:ok, parameters} <- Tune.Program.parameters(program) do
      {:ok, Map.new(parameters, fn {name, value} -> {name, entry(value)} end)}
    end
  end

  @doc "Identifies the program interface required to restore its parameters."
  @spec target_fingerprint(Tune.Program.t()) :: {:ok, String.t()} | {:error, Exception.t()}
  def target_fingerprint(program) do
    with {:ok, parameters} <- Tune.Program.parameters(program) do
      {:ok, contract_hash(parameters, 2)}
    end
  end

  defp contract_hash(parameters, version) do
    parameters
    |> Map.new(fn {name, value} ->
      {name, %{"kind" => kind(value), "fingerprint" => fingerprint(value, version)}}
    end)
    |> hash()
  end

  @doc "Restores validated entries after checking the target program."
  @spec apply_validated(Tune.Program.t(), map(), String.t(), 1 | 2) ::
          {:ok, Tune.Program.t()} | {:error, Exception.t()}
  def apply_validated(program, entries, target, version) do
    with {:ok, parameters} <- Tune.Program.parameters(program),
         :ok <- same_names(parameters, entries),
         :ok <- compatible_version(parameters, version),
         true <- contract_hash(parameters, version) == target,
         {:ok, updates} <- updates(parameters, entries, version) do
      Tune.Program.replace_parameters(program, updates)
    else
      false -> invalid("artifact was learned for a different program contract")
      error -> error
    end
  end

  defp compatible_version(_parameters, 2), do: :ok

  defp compatible_version(parameters, 1) do
    if Enum.any?(Map.values(parameters), &ambiguous?/1) do
      invalid(
        "ambiguous version 1 schema. Restore the trusted original program and re-export it with Tune.dump/1"
      )
    else
      :ok
    end
  end

  defp ambiguous?(%Predictor{signature: signature}),
    do: Enum.any?(signature.inputs ++ signature.outputs, &ambiguous?(&1.schema))

  defp ambiguous?(%Parameter{schema: schema}), do: ambiguous?(schema)
  defp ambiguous?(%type{}) when type in [Zoi.Types.Float, Zoi.Types.Number], do: true
  defp ambiguous?(%Zoi.Types.Map{fields: nil}), do: true

  defp ambiguous?(%Zoi.Types.Map{fields: fields, unrecognized_keys: mode}),
    do: mode != :error or Enum.any?(fields, fn {_, child} -> ambiguous?(child) end)

  defp ambiguous?(%Zoi.Types.Union{schemas: schemas}), do: Enum.any?(schemas, &ambiguous?/1)
  defp ambiguous?(%Zoi.Types.Array{inner: child}), do: ambiguous?(child)
  defp ambiguous?(_schema), do: false

  @doc "Checks the saved parameter entries before applying them."
  @spec validate_entries(map()) :: :ok | {:error, Exception.t()}
  def validate_entries(entries) when is_map(entries) do
    Enum.reduce_while(entries, :ok, fn {name, entry}, :ok ->
      case check_entry(name, entry) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  def validate_entries(_entries), do: invalid("artifact parameters must be an object")

  @doc "Computes a stable digest of the supplied artifact data."
  @spec fingerprint(Predictor.t() | Parameter.t()) :: String.t()
  def fingerprint(value), do: fingerprint(value, 2)

  defp fingerprint(%Predictor{signature: %Signature{inputs: inputs, outputs: outputs}}, version) do
    hash(%{
      "inputs" => field_contract(inputs, version),
      "outputs" => field_contract(outputs, version)
    })
  end

  defp fingerprint(%Parameter{schema: schema}, version),
    do: hash(%{"schema" => schema_contract(schema, version)})

  defp field_contract(fields, version),
    do: Enum.map(fields, &[&1.name, schema_contract(&1.schema, version)])

  defp schema_contract(schema, 1), do: strip(Field.json_schema(schema))

  defp schema_contract(schema, 2) do
    %{"json" => strip(Field.json_schema(schema)), "type" => type_tree(schema)}
  end

  defp type_tree(%Zoi.Types.Map{fields: nil, key_type: key, value_type: value}),
    do: ["record", schema_contract(key, 2), schema_contract(value, 2)]

  defp type_tree(%Zoi.Types.Map{fields: fields, unrecognized_keys: mode}),
    do: ["object", Atom.to_string(mode), Map.new(fields, fn {k, v} -> {k, type_tree(v)} end)]

  defp type_tree(%Zoi.Types.Union{schemas: schemas}),
    do: ["union", Enum.map(schemas, &type_tree/1)]

  defp type_tree(%Zoi.Types.Array{inner: child}), do: ["array", type_tree(child)]
  defp type_tree(%type{} = schema), do: [Atom.to_string(type), Map.get(schema, :coerce, false)]

  defp hash(contract) do
    contract
    |> CanonicalJSON.encode!()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  defp strip(map) when is_map(map) do
    map
    |> Map.drop(@prose_keys)
    |> Map.new(fn {key, value} -> {to_string(key), strip_keyword(to_string(key), value)} end)
  end

  defp strip(value), do: value

  defp strip_keyword(key, fields) when key in ["properties", "patternProperties"],
    do: Map.new(fields, fn {name, schema} -> {to_string(name), strip(schema)} end)

  defp strip_keyword(key, schemas) when key in ["anyOf", "oneOf", "allOf", "prefixItems"],
    do: Enum.map(schemas, &strip/1)

  defp strip_keyword(key, schema) when key in ["items", "additionalProperties", "propertyNames"],
    do: strip(schema)

  defp strip_keyword(_key, value), do: canonical_value(value)

  defp canonical_value(map) when is_map(map),
    do: Map.new(map, fn {key, value} -> {to_string(key), canonical_value(value)} end)

  defp canonical_value(list) when is_list(list), do: Enum.map(list, &canonical_value/1)

  defp canonical_value(value) when is_atom(value) and not is_boolean(value) and not is_nil(value),
    do: Atom.to_string(value)

  defp canonical_value(value), do: value

  defp entry(%Predictor{} = predictor) do
    %{
      "kind" => "predictor",
      "fingerprint" => fingerprint(predictor),
      "instructions" => predictor.signature.instructions,
      "demos" => Enum.map(predictor.demos, &%{"inputs" => &1.inputs, "outputs" => &1.outputs})
    }
  end

  defp entry(%Parameter{} = parameter) do
    %{"kind" => "value", "fingerprint" => fingerprint(parameter), "value" => parameter.value}
  end

  defp kind(%Predictor{}), do: "predictor"
  defp kind(%Parameter{}), do: "value"

  defp check_entry(name, %{"kind" => "predictor"} = entry),
    do: check_entry_shape(@predictor, name, entry)

  defp check_entry(name, %{"kind" => "value"} = entry),
    do: check_entry_shape(@value, name, entry)

  defp check_entry(name, _entry), do: invalid("entry #{inspect(name)} has an unknown kind")

  defp check_entry_shape(schema, name, entry) do
    with {:ok, _entry} <- Input.definition(schema, entry, "entry #{inspect(name)}"), do: :ok
  end

  defp same_names(parameters, entries) do
    expected = parameters |> Map.keys() |> Enum.sort()
    given = entries |> Map.keys() |> Enum.sort()

    if expected == given,
      do: :ok,
      else:
        invalid(
          "artifact entries #{inspect(given)} do not match program parameters #{inspect(expected)}"
        )
  end

  defp updates(parameters, entries, version) do
    Enum.reduce_while(entries, {:ok, %{}}, fn {name, entry}, {:ok, acc} ->
      case update(name, Map.fetch!(parameters, name), entry, version) do
        {:ok, value} -> {:cont, {:ok, Map.put(acc, name, value)}}
        error -> {:halt, error}
      end
    end)
  end

  defp update(name, %Predictor{} = predictor, %{"kind" => "predictor"} = entry, version) do
    with :ok <- same_fingerprint(name, predictor, entry, version),
         {:ok, predictor} <- Predictor.put_instructions(predictor, entry["instructions"]),
         {:ok, demos} <- Demo.new_list(predictor.signature, entry["demos"]) do
      {:ok, %{predictor | demos: demos}}
    else
      {:error, %Error.Invalid.Definition{} = error} ->
        invalid("entry #{inspect(name)}: #{Exception.message(error)}")

      error ->
        error
    end
  end

  defp update(name, %Parameter{} = parameter, %{"kind" => "value"} = entry, version) do
    with :ok <- same_fingerprint(name, parameter, entry, version),
         {:ok, parameter} <- Parameter.put_value(parameter, entry["value"]) do
      {:ok, parameter}
    else
      {:error, %Error.Invalid.Definition{} = error} ->
        invalid("entry #{inspect(name)}: #{Exception.message(error)}")
    end
  end

  defp update(name, _parameter, _entry, _version),
    do: invalid("entry #{inspect(name)} has a different kind than the program")

  defp same_fingerprint(name, parameter, entry, version) do
    if fingerprint(parameter, version) == entry["fingerprint"],
      do: :ok,
      else: invalid("entry #{inspect(name)} was learned for a different field or schema contract")
  end

  defp invalid(message), do: {:error, Error.Invalid.Definition.exception(message: message)}
end
