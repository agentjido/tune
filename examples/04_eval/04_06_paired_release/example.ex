defmodule Tune.Examples.ReleaseGate do
  @moduledoc "Require a correct critical route and a higher mean on the full holdout."
  alias Tune.Examples.Support.PairedEvidence

  def run(opts \\ []) do
    original = %{policy: :baseline}

    study =
      Tune.new(original, run: &route/2)
      |> Tune.data(validation: [%{input: :invoice, expected: "billing"}])
      |> Tune.vary(policy: [:baseline, :challenger])
      |> Tune.score(:route, fn row, output -> if row.expected == output, do: 1, else: 0 end)
      |> Tune.search(:grid)

    {:ok, winner} = Tune.tune(study)
    runner = Keyword.get(opts, :runner, &route/2)

    paired_study =
      Tune.new(original, run: runner)
      |> Tune.data(test: Keyword.get(opts, :holdout, &holdout/0))
      |> Tune.score(:route, fn row, output -> if row.expected == output, do: 1, else: 0 end)
      |> Tune.limit(Keyword.take(opts, [:deadline, :row_timeout, :row_calls, :model_calls]))

    with {:ok, paired} <- Tune.compare(paired_study, winner, split: :test) do
      {:ok, review(paired)}
    end
  end

  def holdout do
    [
      %{id: "critical", input: :critical, expected: "risk-review"},
      %{id: "standard", input: :standard, expected: "billing"},
      %{id: "overflow", input: :overflow, expected: "billing"}
    ]
  end

  def route(%{policy: :baseline}, :critical), do: "risk-review"
  def route(%{policy: :baseline}, _row), do: "general"
  def route(%{policy: :challenger}, :critical), do: "general"
  def route(%{policy: :challenger}, _row), do: "billing"

  defp review(paired) do
    source = PairedEvidence.source(paired, Enum.map(holdout(), & &1.id))
    critical = get_in(paired.rows, ["critical", :metrics, :route])
    {passed, assessment} = assess(paired.metrics.route, critical, source)

    decision =
      cond do
        passed -> :promote
        not paired.complete? -> :hold_incomplete
        critical[:status] in [nil, :unpaired, :error] -> :hold_missing_critical_evidence
        critical.status == :regressed -> :hold_critical_regression
        source.status != :complete -> :hold_incomplete
        true -> :hold
      end

    %{comparison: paired, decision: decision, assessment: assessment}
  end

  if PairedEvidence.plumbline?() do
    alias Plumbline.{Assessment, Check, Standard}

    @release Standard.new!("release", [
               Check.new!("critical", "critical", equals: 1, severity: :critical),
               Check.new!("complete", "complete", equals: true),
               Check.new!("accuracy", "route", direction: :maximize)
             ])

    defp assess(metric, critical, source) do
      facts = %{
        "complete" => source.status == :complete,
        "critical" => critical[:challenger],
        "route" => %{actual: metric.challenger_mean, previous: metric.baseline_mean}
      }

      errors = if critical[:status] == :error, do: %{"critical" => :score_failed}, else: %{}
      result = Plumbline.assess(@release, facts, evidence: %{"route" => source}, errors: errors)
      {Assessment.passed?(result), result}
    end
  else
    defp assess(metric, critical, source) do
      {source.status == :complete and critical[:challenger] == 1 and metric.status == :improved,
       nil}
    end
  end
end
