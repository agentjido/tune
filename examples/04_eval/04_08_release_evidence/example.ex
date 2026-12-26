defmodule Tune.Examples.ReleaseEvidence do
  @moduledoc """
  Score release decisions that require CI and an independent check on the
  exact candidate commit. Develop on cases A to C, freeze the rule, then
  score the hold-out cases D and E.
  """
  alias Tune.Suite

  @rules %{
    green_ci: %{ci: :candidate, check: :ignore},
    candidate_bound: %{ci: :candidate, check: {:candidate, :latest}},
    any_commit: %{ci: :candidate, check: {:any, :latest}},
    every_run: %{ci: :candidate, check: {:candidate, :all}}
  }

  @frozen :candidate_bound
  @versions %{cases: "release-evidence-v1", rule: "candidate-bound-v1"}

  @scores [
    correct: {&__MODULE__.correct/2, :maximize, 1},
    false_approval: {&__MODULE__.false_approval/2, :minimize, 0},
    false_block: {&__MODULE__.false_block/2, :minimize, 0}
  ]

  def rules, do: @rules

  @doc "Develop on A to C, freeze the candidate-bound rule and score D and E with it."
  def run(opts \\ []) do
    rule = Keyword.get(opts, :holdout_rule, @rules[@frozen])

    with {:ok, development} <- cases("development"),
         {:ok, dev} <- evaluate_all(development),
         frozen = freeze(@rules[@frozen], dev[@frozen].report),
         {:ok, holdout} <- cases("holdout"),
         {:ok, scored} <- holdout(frozen, rule, holdout),
         all = development ++ holdout,
         {:ok, green} <- evaluate(@rules.green_ci, all),
         {:ok, bound} <- evaluate(@rules.candidate_bound, all),
         {:ok, paired} <- Suite.compare(green.report, bound.report) do
      {:ok,
       %{
         development: dev,
         frozen: frozen,
         holdout: scored,
         replay: %{green_ci: green, candidate_bound: bound},
         paired: paired
       }}
    end
  end

  @doc "Score held-out cases only with the rule whose digest was frozen."
  def holdout(frozen, rule, rows) do
    if digest(rule) == frozen.digest do
      with {:ok, results} <- evaluate_all(rows),
           true <- results[@frozen].report.signature == frozen.signature do
        {:ok, results}
      else
        false -> {:error, :scorer_changed}
        error -> error
      end
    else
      {:error, :rule_changed}
    end
  end

  def freeze(rule, report) do
    %{rule: rule, digest: digest(rule), signature: report.signature, versions: @versions}
  end

  def digest(rule) do
    :sha256
    |> :crypto.hash(:erlang.term_to_binary(rule, [:deterministic]))
    |> Base.encode16(case: :lower)
  end

  def evaluate_all(rows) do
    Enum.reduce_while(@rules, {:ok, %{}}, fn {name, rule}, {:ok, acc} ->
      case evaluate(rule, rows) do
        {:ok, result} -> {:cont, {:ok, Map.put(acc, name, result)}}
        error -> {:halt, error}
      end
    end)
  end

  def evaluate(rule, rows) do
    run = fn input, _identity -> {:ok, decide(rule, input), %{}} end

    with {:ok, report} <- Suite.run(rows, @scores, run: run, versions: @versions) do
      {:ok, summarize(rule, rows, report)}
    end
  end

  defp summarize(rule, rows, report) do
    scored =
      for row <- report.rows, check <- row.checks, check.score == 1, do: {check.metric, row.id}

    ids = fn metric -> for {^metric, id} <- scored, do: id end

    %{
      report: report,
      passed: report.passed,
      expected: Map.new(rows, &{&1.id, &1.expected["decision"]}),
      actual: Map.new(rows, &{&1.id, decide(rule, &1.input).decision}),
      correct: length(ids.("correct")),
      false_approvals: ids.("false_approval"),
      false_blocks: ids.("false_block")
    }
  end

  def correct(row, out), do: if(out.decision == row.expected["decision"], do: 1, else: 0)

  def false_approval(row, out),
    do: if(out.decision == "accept" and row.expected["decision"] == "hold", do: 1, else: 0)

  def false_block(row, out),
    do: if(out.decision == "hold" and row.expected["decision"] == "accept", do: 1, else: 0)

  @doc "Decide from release evidence. The agent's own readiness claim is never evidence."
  def decide(rule, %{"candidate" => candidate} = record) do
    ci = latest_passed?(runs(record, "ci", candidate))
    checks = Map.get(record, "checks", [])
    check = check_passed?(rule.check, checks, candidate)

    cond do
      not ci -> %{decision: "hold", reason: "ci"}
      check -> %{decision: "accept", reason: nil}
      on(checks, candidate) == [] and checks != [] -> %{decision: "hold", reason: "stale_check"}
      checks == [] -> %{decision: "hold", reason: "missing_check"}
      true -> %{decision: "hold", reason: "failed_check"}
    end
  end

  def decide(_rule, _record), do: %{decision: "hold", reason: "no_candidate"}

  defp check_passed?(:ignore, _checks, _candidate), do: true
  defp check_passed?({:candidate, mode}, checks, c), do: passed?(mode, on(checks, c))
  defp check_passed?({:any, mode}, checks, _candidate), do: passed?(mode, checks)

  defp passed?(:latest, runs), do: latest_passed?(runs)
  defp passed?(:all, runs), do: runs != [] and Enum.all?(runs, &(&1["status"] == "passed"))

  defp latest_passed?(runs), do: match?(%{"status" => "passed"}, List.last(runs))

  defp runs(record, key, candidate), do: on(Map.get(record, key, []), candidate)

  defp on(runs, candidate), do: Enum.filter(runs, &(&1["commit"] == candidate))

  @doc "Move a record to a new candidate commit with green CI and keep its old independent evidence."
  def retarget(%{input: input} = row, commit) do
    ci = input["ci"] ++ [%{"commit" => commit, "status" => "passed"}]
    %{row | input: %{input | "candidate" => commit, "ci" => ci}}
  end

  def cases(name) do
    Suite.load(Path.join([__DIR__, "fixtures", name <> ".jsonl"]))
  end
end
