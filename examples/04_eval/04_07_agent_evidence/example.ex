defmodule Tune.Examples.AgentEvidence do
  @moduledoc "Check lookup evidence before recommending an agent configuration."
  alias Tune.AgentTrace
  alias Tune.Artifact
  alias Tune.Examples.Support.{PairedEvidence, Transport}
  alias Tune.Scores.ToolSuccess
  alias Tune.Scores.ToolUseCorrectness
  alias Tune.Suite

  @test_ids ~w(test-1 test-2)

  @rules [
    answer: {%Tune.Scores.Check{kind: :equal, path: [:response], value: "open"}, :maximize, 1},
    attempts: {%ToolUseCorrectness{}, :maximize, 1},
    completed: {%ToolSuccess{}, :maximize, 1}
  ]

  def replay do
    with {:ok, guess} <- saved("guess"),
         {:ok, verified} <- saved("verified"),
         {:ok, before} <- Suite.run([guess], @rules),
         {:ok, after_lookup} <- Suite.run([verified], @rules),
         {:ok, missing} <- Suite.run([put_in(verified.output.tool_calls, nil)], @rules),
         {:ok, forward} <- Suite.compare(before, after_lookup),
         {:ok, reverse} <- Suite.compare(after_lookup, before),
         {:ok, deleted} <- Suite.compare(after_lookup, missing) do
      {:ok,
       %{
         guess: before,
         verified: after_lookup,
         forward: forward,
         reverse: reverse,
         deleted: deleted
       }}
    end
  end

  defp saved(name) do
    path = Path.join([__DIR__, "fixtures", name <> ".jsonl"])
    with {:ok, [row]} <- Suite.load(path), do: AgentTrace.parse(row)
  end

  def run(opts \\ []) do
    training = tickets(["train-1", "train-2"])
    validation = tickets(["val-1", "val-2"])
    test = tickets(@test_ids)
    original = %{policy: "guess"}

    study =
      Tune.new(original, run: Keyword.get(opts, :runner, &host/2))
      |> Tune.data(train: training, validation: validation, test: test)
      |> Tune.score(:answer, fn row, out ->
        if row.expected.response == out.response, do: 1, else: 0
      end)
      |> Tune.score(:lookup, %ToolSuccess{})
      |> Tune.score(:cost, fn out -> out.cost end, direction: :minimize)
      |> Tune.select(:lookup)
      |> Tune.limit(model_calls: 8)

    with {:ok, train} <- Tune.evaluate(study, :train),
         {:ok, winner} <- select(study, opts),
         {:ok, artifact} <- Tune.dump(winner),
         {:ok, json} <- Artifact.encode(artifact),
         {:ok, decoded} <- Artifact.decode(json),
         {:ok, restored} <- Tune.load(decoded, original),
         {:ok, comparison} <- Tune.compare(study, decoded, split: :test) do
      {recommend, assessment} = review(winner, comparison, Keyword.get(opts, :max_cost, 1))

      {:ok,
       %{
         training: train,
         winner: winner,
         restored: restored,
         comparison: comparison,
         decision: if(recommend, do: :recommend, else: :hold),
         assessment: assessment,
         rollback: original,
         artifact: json
       }}
    end
  end

  @doc "Compare a two-policy grid with a scripted GEPA proposal on the same tickets."
  def benchmark do
    stub = Transport.script([Transport.chat(new_instruction: "lookup")])

    proposal = [
      model: Transport.model(),
      adapter: Tune.Adapter.Chat,
      request_options: Transport.request_options(stub)
    ]

    for strategy <- [:grid, :gepa] do
      counter = :counters.new(1, [])

      run = fn config, input ->
        :counters.add(counter, 1, 1)
        host(config, input)
      end

      study =
        Tune.new(%{policy: "guess"}, run: run, proposal: proposal)
        |> Tune.data(
          train: tickets(["tr1", "tr2"]),
          validation: tickets(["v1", "v2"]),
          test: tickets(["t1", "t2"])
        )
        |> Tune.score(:completed, %ToolSuccess{})
        |> Tune.score(:answer, fn row, out ->
          if out.response == row.expected.response, do: 1, else: 0
        end)
        |> Tune.select(:completed)
        |> Tune.limit(model_calls: 4, seed: 42)
        |> configure(strategy)

      {:ok, %{selected: :candidate} = report} = Tune.verify(study)
      {:ok, artifact} = Tune.dump_verified(report)
      {:ok, comparison} = Tune.compare(study, artifact, split: :test)
      true = comparison.complete?

      %{
        strategy: strategy,
        candidates: length(report.search.history),
        target_runs: :counters.get(counter, 1),
        proposals: length(Transport.requests(stub)),
        paired: comparison.metrics.completed.paired_count,
        answer_delta: comparison.metrics.answer.delta,
        completion_delta: comparison.metrics.completed.delta,
        test_score: report.test.selected_score
      }
    end
  end

  defp configure(study, :grid),
    do: study |> Tune.vary(policy: ["guess", "lookup"]) |> Tune.search(:grid)

  defp configure(study, :gepa),
    do:
      Tune.search(study, :gepa,
        parameter: :policy,
        objective: "Look up ticket status",
        max_iterations: 1,
        minibatch_size: 2
      )

  defp select(study, opts) do
    study
    |> Tune.vary(policy: ["guess", "lookup"])
    |> Tune.search(:grid)
    |> Tune.limit(evaluations: Keyword.get(opts, :evaluations, 2), seed: 42)
    |> Tune.tune()
  end

  defp tickets(ids) do
    for id <- ids,
        do: %{
          id: id,
          input: %{ticket: id},
          expected: %{response: "open", required_tools: ["lookup"]}
        }
  end

  def host(%{policy: policy}, %{ticket: _id}) do
    calls = if policy == "lookup", do: [%{name: "lookup", status: "ok"}], else: []
    %{response: "open", tool_calls: calls, cost: length(calls)}
  end

  if PairedEvidence.plumbline?() do
    alias Plumbline.{Assessment, Check, Standard}

    defp review(winner, test, max_cost) do
      tickets =
        for id <- @test_ids do
          Standard.new!(id, [
            Check.new!("answer", id <> ".answer", equals: 1),
            Check.new!("lookup", id <> ".lookup", equals: 1),
            Check.new!("cost", id <> ".cost", max: max_cost)
          ])
        end

      standard =
        Standard.new!("agent", [
          Check.new!("search", "search", equals: true),
          Check.new!("paired", "paired", equals: true),
          Check.new!("improvement", "lookup", direction: :maximize)
          | tickets
        ])

      metric = test.metrics.lookup
      source = PairedEvidence.source(test, @test_ids)

      facts = %{
        "search" => winner.complete?,
        "paired" => source.status == :complete,
        "lookup" => %{actual: metric.challenger_mean, previous: metric.baseline_mean}
      }

      scores =
        for {id, row} <- test.rows,
            {name, score} <- row.metrics,
            into: facts,
            do: {"#{id}.#{name}", score.challenger}

      errors =
        for {id, row} <- test.rows,
            {name, %{status: :error}} <- row.metrics,
            into: %{},
            do: {"#{id}.#{name}", :score_failed}

      result = Plumbline.assess(standard, scores, errors: errors, evidence: %{"lookup" => source})
      {Assessment.passed?(result), result}
    end
  else
    defp review(winner, test, max_cost) do
      passed =
        winner.complete? and PairedEvidence.source(test, @test_ids).status == :complete and
          test.metrics.lookup.status == :improved and
          Enum.all?(test.challenger.observations, fn %{scores: scores} ->
            scores.lookup == 1 and scores.answer == 1 and scores.cost <= max_cost
          end)

      {passed, nil}
    end
  end
end
