defmodule Tune.Examples.AgentEvidence do
  @moduledoc "Check lookup evidence before recommending an agent configuration."
  alias Tune.AgentTrace
  alias Tune.Artifact
  alias Tune.Examples.Support.Transport
  alias Tune.Scores.Check
  alias Tune.Scores.ToolSuccess
  alias Tune.Scores.ToolUseCorrectness
  alias Tune.Suite

  @rules [
    answer: {%Check{kind: :equal, path: [:response], value: "open"}, :maximize, 1},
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
    test = tickets(["test-1", "test-2"])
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
      decision = decide(winner, comparison, Keyword.get(opts, :max_cost, 1))

      {:ok,
       %{
         training: train,
         winner: winner,
         restored: restored,
         comparison: comparison,
         decision: decision,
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

  defp decide(winner, test, max_cost) do
    complete =
      winner.complete? and test.complete? and test.case_ids != [] and
        Enum.all?(test.metrics, fn {_, metric} -> metric.paired_count == length(test.case_ids) end)

    if complete and Enum.all?(test.challenger.observations, &passes?(&1, max_cost)) and
         test.metrics.lookup.delta > 0 do
      :recommend
    else
      :hold
    end
  end

  defp passes?(%{status: :ok, scores: %{lookup: lookup, answer: answer, cost: cost}}, max_cost),
    do: lookup == 1 and answer == 1 and cost <= max_cost

  defp passes?(_, _), do: false
end
