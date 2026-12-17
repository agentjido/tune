defmodule Tune.Adapter.Text do
  @moduledoc false

  alias Tune.Error
  alias Tune.Field
  alias Tune.Signature

  @doc "Lists the input and output fields in signature order."
  @spec field_descriptions(Signature.t()) :: String.t()
  def field_descriptions(%Signature{inputs: inputs, outputs: outputs}) do
    Enum.join(
      [
        "Your input fields are:",
        numbered(inputs),
        "Your output fields are:",
        numbered(outputs)
      ],
      "\n"
    )
  end

  @doc "Formats the signature instructions as a prompt objective."
  @spec objective(Signature.t()) :: String.t()
  def objective(%Signature{instructions: instructions}) do
    indented =
      instructions
      |> String.split("\n")
      |> Enum.map_join("\n", &("        " <> &1))

    "In adhering to this structure, your objective is: \n" <> indented
  end

  @doc "Builds the delimiter for a named field."
  @spec header(String.t()) :: String.t()
  def header(name), do: "[[ ## #{name} ## ]]"

  @doc "Renders each field value under its delimiter."
  @spec marked_fields([Field.t()], map()) :: String.t()
  def marked_fields(fields, values) do
    Enum.map_join(fields, "\n\n", fn field ->
      header(field.name) <> "\n" <> format_value(Map.fetch!(values, field.name), field.schema)
    end)
  end

  @doc "Encodes a value for the prompt according to its field schema."
  @spec format_value(term(), Zoi.schema()) :: String.t()
  def format_value(value, schema) when is_binary(value) do
    if Field.text_valued?(schema), do: value, else: JSON.encode!(value)
  end

  def format_value(value, _schema), do: JSON.encode!(value)

  @doc "Describes a schema in the format instructions."
  @spec type_label(Zoi.schema()) :: String.t()
  def type_label(%Zoi.Types.String{}), do: "string"
  def type_label(%Zoi.Types.Integer{}), do: "integer"
  def type_label(%Zoi.Types.Float{}), do: "number"
  def type_label(%Zoi.Types.Number{}), do: "number"
  def type_label(%Zoi.Types.Boolean{}), do: "boolean"
  def type_label(%Zoi.Types.Null{}), do: "null"
  def type_label(%Zoi.Types.Enum{}), do: "enum"
  def type_label(%Zoi.Types.Literal{value: value}), do: "literal #{JSON.encode!(value)}"
  def type_label(%Zoi.Types.Array{inner: inner}), do: "array of #{type_label(inner)}"
  def type_label(%Zoi.Types.Map{}), do: "object"

  def type_label(%Zoi.Types.Union{schemas: schemas}),
    do: Enum.map_join(schemas, " or ", &type_label/1)

  @doc "Returns a constraint for the generated value, or nil for free text."
  @spec value_requirement(Zoi.schema()) :: String.t() | nil
  def value_requirement(%Zoi.Types.String{}), do: nil

  def value_requirement(%Zoi.Types.Enum{values: values}) do
    "must exactly match (no extra characters) one of: " <>
      Enum.map_join(values, "; ", &elem(&1, 1))
  end

  def value_requirement(schema) do
    if Field.text_valued?(schema),
      do: nil,
      else: "must adhere to the JSON schema: " <> JSON.encode!(Field.json_schema(schema))
  end

  @doc "Builds a sample output slot for a field."
  @spec placeholder(Field.t()) :: String.t()
  def placeholder(%Field{name: name, schema: schema}) do
    case value_requirement(schema) do
      nil -> "{#{name}}"
      requirement -> "{#{name}}        # note: the value you produce #{requirement}"
    end
  end

  @doc "Describes the order in which the model must return the fields."
  @spec field_order_hint([Field.t()], (String.t() -> String.t()), String.t()) :: String.t()
  def field_order_hint([first | rest], render_name, lead) do
    tail =
      Enum.map(rest, fn field ->
        "then #{render_name.(field.name)}#{format_hint(field.schema)}"
      end)

    Enum.join(
      [lead <> "#{render_name.(first.name)}#{format_hint(first.schema)}" | tail],
      ", "
    )
  end

  defp format_hint(schema) do
    if Field.text_valued?(schema),
      do: "",
      else: " (must be formatted as valid JSON: #{type_label(schema)})"
  end

  @doc "Decodes field text and validates it against the field schema."
  @spec decode_field(Field.t(), String.t()) :: {:ok, term()} | {:error, Exception.t()}
  def decode_field(%Field{schema: schema, name: name}, text) do
    cond do
      Field.text_valued?(schema) and Field.nullable?(schema) and text == "null" ->
        {:ok, nil}

      Field.text_valued?(schema) ->
        {:ok, text}

      true ->
        case JSON.decode(text) do
          {:ok, value} ->
            {:ok, value}

          {:error, _} ->
            {:error,
             Error.Output.Parse.exception(
               message: "field #{inspect(name)} is not valid JSON",
               field: name,
               reply: text
             )}
        end
    end
  end

  defp numbered(fields) do
    fields
    |> Enum.with_index(1)
    |> Enum.map_join("\n", fn {field, index} ->
      base = "#{index}. `#{field.name}` (#{type_label(field.schema)})"
      if field.description, do: base <> ": " <> field.description, else: base
    end)
  end

  @doc "Returns a parse failure with the reply and field."
  @spec parse_error(String.t(), term(), term()) :: {:error, Exception.t()}
  def parse_error(message, field, reply),
    do: {:error, Error.Output.Parse.exception(message: message, field: field, reply: reply)}

  @doc "Returns an invalid adapter option."
  @spec option_error(term(), String.t()) :: {:error, Exception.t()}
  def option_error(option, message),
    do: {:error, Error.Invalid.Option.exception(option: option, message: message)}
end
