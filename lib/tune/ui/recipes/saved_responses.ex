defmodule Tune.UI.Recipes.SavedResponses do
  @moduledoc "Scores a saved single-turn dataset with retrieval judges or deterministic reference scores."
  @behaviour Tune.UI.Recipe

  alias Tune.Input
  alias Tune.Limits
  alias Tune.Replay

  @schema Zoi.map(%{
            "model" => Zoi.string(),
            "metric" =>
              Zoi.enum(~w(retrieval faithfulness context_precision normalized_match token_f1)),
            "strategy_options" => Zoi.map() |> Zoi.nullable(),
            "limits" => Zoi.map() |> Zoi.nullable()
          })

  @impl true
  def id, do: "saved_responses"

  @impl true
  def label, do: "Saved responses"

  @impl true
  def description,
    do: "Score saved answers with model judges or compare them with reference text offline."

  @impl true
  def default_config do
    %{
      "model" => "openai:gpt-4o-mini",
      "metric" => "retrieval",
      "strategy_options" => %{},
      "limits" => %{"model_calls" => 100}
    }
  end

  @impl true
  def normalize_config(config) do
    with {:ok, config} <-
           Input.definition(
             @schema,
             Map.merge(default_config(), config),
             "saved response settings"
           ),
         {:ok, limits} <- Limits.workbench(config["limits"] || %{}) do
      {:ok, Map.put(config, "limits", Map.put_new(limits, :model_calls, 100))}
    end
  end

  @impl true
  def normalize_data(%{test: rows} = data) do
    with {:ok, rows} <- Tune.UI.RecipeInput.rows(rows, :test, &Replay.parse/1) do
      {:ok, %{data | test: rows}}
    end
  end

  def normalize_data(data), do: {:ok, data}

  @doc "Checks whether the selected metric can run without a model."
  @spec local?(map()) :: boolean()
  def local?(study), do: study.config["metric"] in ["normalized_match", "token_f1"]

  @impl true
  def build(study) do
    pipeline = Tune.replay(Map.get(study.data, :test, []))

    limits =
      Map.take(study.config["limits"], [
        :model_calls,
        :cases,
        :deadline,
        :row_timeout,
        :row_calls,
        :concurrency
      ])

    with {:ok, pipeline} <- score(pipeline, study.config["metric"], study.config["model"]) do
      {:ok, %{pipeline | limits: limits}}
    end
  end

  defp score(pipeline, "token_f1", _),
    do: {:ok, Tune.score(pipeline, :token_f1, %Tune.Scores.Answer{metric: :f1})}

  defp score(pipeline, "normalized_match", _),
    do: {:ok, Tune.score(pipeline, :normalized_match, %Tune.Scores.Answer{})}

  defp score(pipeline, "faithfulness", model) do
    with {:ok, judge} <- Tune.Scores.Faithfulness.new(model: model),
         do: {:ok, Tune.score(pipeline, :faithfulness, judge)}
  end

  defp score(pipeline, "context_precision", model) do
    with {:ok, judge} <- Tune.Scores.ContextPrecision.new(model: model),
         do: {:ok, Tune.score(pipeline, :context_precision, judge)}
  end

  defp score(pipeline, "retrieval", model) do
    with {:ok, scored} <- score(pipeline, "faithfulness", model),
         do: score(scored, "context_precision", model)
  end

  @impl true
  def preview_input(_study) do
    {:error,
     Tune.Error.Invalid.Option.exception(
       option: :preview,
       message: "saved responses have no target prompt"
     )}
  end
end
