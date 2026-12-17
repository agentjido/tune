defmodule Tune.UI.Recipes.Routing do
  @moduledoc "A local Elixir threshold search with a held-out test split."
  @behaviour Tune.UI.Recipe

  alias Tune.Input
  alias Tune.UI.RecipeInput

  @risk Zoi.integer() |> Zoi.gte(0) |> Zoi.max(100)
  @config Zoi.map(%{
            "threshold" => @risk,
            "choices" => Zoi.array(@risk) |> Zoi.min(1) |> Zoi.max(101)
          })
  @row Zoi.map(%{
         id: Input.nonblank_string(),
         input: @risk,
         expected: Zoi.enum(~w(standard review))
       })

  @impl true
  def id, do: "routing"
  @impl true
  def label, do: "Review threshold"
  @impl true
  def description, do: "Tune a plain Elixir function that routes tickets by risk. No model calls."
  @impl true
  def default_config, do: %{"threshold" => 50, "choices" => [50, 60, 70]}

  @impl true
  def normalize_config(config) do
    Input.definition(@config, Map.merge(default_config(), config), "routing settings")
  end

  @impl true
  def normalize_data(data), do: RecipeInput.splits(data, &row/1)

  defp row(%{} = row),
    do: Input.definition(@row, Input.fields(row, [:id, :input, :expected]), "ticket")

  defp row(_), do: Input.invalid("expected a ticket with an id, input and expected label")

  @impl true
  def build(study) do
    target = %{threshold: study.config["threshold"]}
    data = Map.reject(study.data, fn {_, rows} -> rows == [] end)

    pipeline =
      Tune.new(target, run: &route/2)
      |> Tune.data(data)
      |> Tune.vary(threshold: Enum.uniq(study.config["choices"]))
      |> Tune.score(:accuracy, %Tune.Scores.Classification{})
      |> Tune.search(:grid)

    {:ok, pipeline}
  end

  @doc "Routes risk scores at or above the configured threshold to review."
  @spec route(map(), number()) :: String.t()
  def route(%{threshold: threshold}, risk),
    do: if(risk >= threshold, do: "review", else: "standard")

  @impl true
  def preview_input(study) do
    case Enum.find_value([:validation, :test, :train], &List.first(study.data[&1] || [])) do
      nil -> Input.invalid("add at least one data row before preview")
      row -> {:ok, row.input}
    end
  end
end
