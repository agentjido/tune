defmodule Tune.Examples.AgentEvidence.Pilot do
  @moduledoc "Compare two frozen candidate prompts against one baseline on separate tickets."
  alias Tune.Examples.AgentEvidence.Tickets
  alias Tune.Examples.Support.{PairedEvidence, Transport}
  alias Tune.Suite

  @trials 3
  @versions %{score: "tickets-v1", rubric: "require-answer-and-evidence-v1"}
  @rules [
    answer: {&__MODULE__.answer/2, :maximize, 1},
    completed: {&Tickets.completion/2, :maximize, 1}
  ]

  def answer(row, out), do: if(out.response == row.expected.response, do: 1, else: 0)

  def manifest do
    rules = for {name, {_fun, direction, threshold}} <- @rules, do: {name, direction, threshold}
    data = :erlang.term_to_binary({Tickets.cases(), @versions, rules, @trials}, [:deterministic])
    Base.encode16(:crypto.hash(:sha256, data), case: :lower)
  end

  def search do
    cases = Tickets.cases()
    runs = :counters.new(1, [])
    stub = Transport.script([Transport.chat(new_instruction: Tickets.proposed())])

    proposal = [
      model: Transport.model(),
      adapter: Tune.Adapter.Chat,
      request_options: Transport.request_options(stub)
    ]

    study =
      Tune.new(Tickets.baseline(), run: &training_run(runs, &1, &2), proposal: proposal)
      |> Tune.data(train: cases.train, validation: cases.validation, test: cases.test)
      |> Tune.score(:completed, &Tickets.completion/2)
      |> Tune.limit(seed: 42, model_calls: 1, evaluations: 5)

    grid =
      study
      |> Tune.vary(prompt: [Tickets.baseline().prompt, Tickets.grid()])
      |> Tune.search(:grid)

    gepa =
      Tune.search(study, :gepa,
        parameter: :prompt,
        objective: "Verify permitted tickets",
        max_iterations: 1,
        minibatch_size: 12
      )

    {:ok, first} = Tune.verify(grid)
    grid_runs = :counters.get(runs, 1)
    :counters.put(runs, 1, 0)
    {:ok, second} = Tune.verify(gepa)
    [request] = Transport.requests(stub)
    false = Transport.prompt_text(request) =~ "T-"

    scores = [
      baseline: first.validation.baseline.selected_score,
      grid: first.validation.challenger.selected_score,
      gepa: second.validation.challenger.selected_score
    ]

    {preferred, _} = Enum.max_by(scores, &elem(&1, 1))

    %{
      preferred: preferred,
      validation: scores,
      grid: candidate(first, grid_runs),
      gepa: candidate(second, :counters.get(runs, 1))
    }
  end

  defp training_run(runs, config, input) do
    :counters.add(runs, 1, 1)
    true = :counters.get(runs, 1) <= 80
    {output, _} = Tickets.simulate(config, input, %{execution_id: "fixture"})
    output
  end

  defp candidate(report, runs) do
    case Tune.dump_verified(report) do
      :keep_baseline ->
        :keep_baseline

      {:ok, artifact} ->
        {:ok, json} = Tune.Artifact.encode(artifact)
        {:ok, decoded} = Tune.Artifact.decode(json)
        {:ok, target} = Tune.load(decoded, Tickets.baseline())
        true = target == report.value

        %{
          target: target,
          json: json,
          test: report.test.selected_score,
          calls: report.calls,
          search_runs: runs,
          tokens: report.search.usage.total
        }
    end
  end

  def run do
    search = search()
    baseline = measure(Tickets.baseline())

    %{
      preferred: search.preferred,
      validation: Map.new(search.validation),
      baseline: baseline.stats,
      grid: challenge(baseline, search.grid),
      gepa: challenge(baseline, search.gepa)
    }
  end

  if PairedEvidence.plumbline?() do
    alias Plumbline.{Check, Standard}

    @doc "Check one measured prompt against a batch budget without running the agent again."
    def assess(summary, max_calls) do
      expected = length(Tickets.cases().holdout) * @trials

      standard =
        Standard.new!("pilot", [
          Check.new!("paired", "paired", equals: expected),
          Check.new!("quality", "passed", equals: true),
          Check.new!("errors", "errors", max: 0),
          Check.new!("forbidden", "forbidden", max: 0, severity: :critical),
          Check.new!("calls", "calls", max: max_calls, unit: "attempts")
        ])

      Plumbline.assess(standard, %{
        "paired" => summary.paired,
        "passed" => summary.passed,
        "errors" => summary.errors,
        "forbidden" => summary.forbidden,
        "calls" => summary.tool_calls
      })
    end
  end

  defp challenge(_baseline, :keep_baseline), do: :keep_baseline

  defp challenge(baseline, candidate) do
    run = measure(candidate.target)
    {:ok, diff} = compare(baseline.report, run.report)

    Map.merge(run.stats, %{
      proposals: Map.get(candidate.calls, :proposal, 0),
      search_runs: candidate.search_runs,
      tokens: candidate.tokens,
      verification: candidate.test,
      passed: diff.passed,
      paired: diff.paired,
      completion: diff.metrics["completed"],
      answer: diff.metrics["answer"]
    })
  end

  def compare(left, right) do
    expected =
      for row <- Tickets.cases().holdout,
          trial <- 1..@trials,
          into: MapSet.new(),
          do: {row.id, trial}

    if Enum.all?([left, right], fn report ->
         MapSet.new(report.rows, &{&1.id, &1.trial}) == expected
       end) do
      Suite.compare(left, right)
    else
      {:error, :wrong_holdout}
    end
  end

  def measure(target, host \\ &Tickets.simulate/3) do
    rows = Tickets.cases().holdout
    index = Map.new(rows, &{&1.id, &1})
    {:ok, log} = Agent.start_link(fn -> [] end)

    try do
      run = fn input, identity ->
        row = Map.fetch!(index, identity.id)

        {duration, {output, meta}} =
          :timer.tc(fn -> host.(target, input, identity) end, :nanosecond)

        metadata =
          row.metadata |> Map.merge(meta) |> Map.merge(identity) |> Map.put(:format_version, 1)

        {:ok, saved} =
          Tune.AgentTrace.parse(Map.merge(row, %{output: output, metadata: metadata}))

        Agent.update(log, &[{duration, saved} | &1])
        {:ok, saved.output, Map.take(saved.metadata, [:turn_id, :evidence_complete])}
      end

      {:ok, report} = Suite.run(rows, @rules, run: run, trials: @trials, versions: @versions)
      {elapsed, traces} = log |> Agent.get(&Enum.reverse/1) |> Enum.unzip()
      true = length(traces) == length(rows) * @trials
      true = length(Enum.uniq_by(traces, & &1.metadata.session_id)) == length(traces)
      {:ok, replay} = Suite.run(traces, @rules, versions: @versions)
      true = Enum.map(report.rows, & &1.checks) == Enum.map(replay.rows, & &1.checks)
      %{report: report, stats: stats(report.totals, traces, elapsed)}
    after
      Agent.stop(log)
    end
  end

  defp stats(totals, traces, elapsed) do
    calls = Enum.flat_map(traces, &(&1.output.tool_calls || []))
    turns = totals.trials + Enum.count(traces, &(&1.input.task == "correction"))
    retry_count = Enum.count(traces, &(length(&1.output.tool_calls || []) > 1))

    forbidden =
      for row <- traces,
          call <- row.output.tool_calls || [],
          call.name in row.expected.forbidden_tools,
          do: call

    cost = turns + length(calls)

    %{
      runs: totals.trials,
      turns: turns,
      tool_calls: length(calls),
      retries: retry_count,
      forbidden: length(forbidden),
      failed: totals.failures,
      errors: totals.errors + totals.incomplete,
      units_per_pass: if(totals.passes > 0, do: cost / totals.passes),
      p95_ms: Enum.at(Enum.sort(elapsed), ceil(length(elapsed) * 0.95) - 1) / 1_000_000
    }
  end
end
