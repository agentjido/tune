defmodule Tune.UI.Examples do
  @moduledoc false

  alias Tune.UI.Examples.Support
  alias Tune.UI.Runner
  alias Tune.UI.Store
  alias Tune.UI.Study

  @doc "Returns the saved response example with its evaluation data."
  @spec responses() :: map()
  def responses do
    %{
      name: "Saved responses",
      recipe: "saved_responses",
      config: %{"metric" => "normalized_match"},
      data: %{
        test: [
          saved(
            "capital",
            "What is the capital of France?",
            "Paris",
            "PARIS.",
            "Paris is the capital of France."
          ),
          saved(
            "river",
            "Which river flows through London?",
            "Thames",
            "Seine",
            "London is on the River Thames."
          ),
          saved(
            "currency",
            "Which currency does Spain use?",
            "Euro",
            "euro",
            "Spain uses the euro."
          )
        ]
      }
    }
  end

  defp saved(id, question, reference, answer, context) do
    %{
      id: id,
      input: %{"user_input" => question, "retrieved_contexts" => [context]},
      expected: reference,
      output: answer
    }
  end

  @doc "Returns the ticket routing example with labeled risk scores."
  @spec routing() :: map()
  def routing do
    %{
      name: "Ticket routing",
      recipe: "routing",
      data: %{
        validation: [
          %{id: "a", input: 52, expected: "standard"},
          %{id: "b", input: 61, expected: "review"}
        ],
        test: [
          %{id: "c", input: 55, expected: "standard"},
          %{id: "d", input: 64, expected: "review"}
        ]
      }
    }
  end

  @doc "Creates the example study and starts its baseline, grid and GEPA evaluations."
  @spec open_agent() :: {:ok, map()} | {:error, term()}
  def open_agent do
    with {:ok, study} <- Store.create_study(agent("GEPA")),
         {:ok, baseline} <- replay(study, "Baseline"),
         {:ok, grid} <- replay(study, "Grid"),
         {:ok, gepa} <- Runner.start(study, :evaluate) do
      {:ok, %{baseline: baseline, grid: grid, gepa: gepa}}
    end
  end

  defp replay(study, revision) do
    with {:ok, snapshot} <- Study.update(study, agent(revision)) do
      Runner.start(snapshot, :evaluate)
    end
  end

  defp agent(revision) do
    %{
      name: "Support agent",
      recipe: "agent_traces",
      config: %{"revision" => revision},
      data: %{test: Support.traces(revision)}
    }
  end

  @doc "Returns the grounded question answering example."
  @spec grounded_qa() :: map()
  def grounded_qa do
    %{
      name: "Grounded QA example",
      recipe: "structured_prompt",
      config: %{
        "instructions" =>
          "Answer the question using only the supplied context. Return unknown when the context does not contain the answer.",
        "input_name" => "input",
        "output_name" => "output",
        "output_type" => "string",
        "model" => "openai:gpt-4o-mini",
        "teacher_model" => "",
        "proposal_model" => "",
        "adapter" => "chat",
        "strategy" => "labeled_few_shot",
        "strategy_options" => %{"k" => 2, "sample" => false},
        "limits" => %{"model_calls" => 24, "seed" => 0}
      },
      data: %{
        train: [
          row("The Eiffel Tower is in Paris.", "Where is the Eiffel Tower?", "Paris"),
          row(
            "Jane Austen wrote Pride and Prejudice.",
            "Who wrote Pride and Prejudice?",
            "Jane Austen"
          )
        ],
        validation: [
          row(
            "Plants absorb carbon dioxide during photosynthesis.",
            "Which gas do plants absorb?",
            "carbon dioxide"
          )
        ],
        test: [
          row(
            "Jupiter is the largest planet in the solar system.",
            "What is the largest planet?",
            "Jupiter"
          )
        ]
      }
    }
  end

  defp row(context, question, answer) do
    %{
      "inputs" => %{"input" => "Context: #{context}\nQuestion: #{question}"},
      "labels" => %{"output" => answer}
    }
  end
end
