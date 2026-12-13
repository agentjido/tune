defmodule Tune.SuiteTest do
  use ExUnit.Case, async: true
  alias Tune.Examples.Support.Transport
  alias Tune.Scores.Check
  alias Tune.Scores.Rubric
  alias Tune.Scores.ToolSuccess
  alias Tune.Scores.ToolUseCorrectness
  alias Tune.Suite

  @row %{id: "a", input: "q", expected: "yes", output: "yes", metadata: %{group: "g"}}
  @rule [answer: {%Check{kind: :equal, value: "yes"}, :maximize, 1}]

  test "trial identities, majority ties, minimums and rejudgment" do
    owner = self()

    runner = fn "q", identity ->
      send(owner, {:called, identity})
      if identity.trial == 2, do: "no", else: "yes"
    end

    for {policy, n, expected} <- [
          {:all, 3, false},
          {:any, 3, true},
          {:majority, 3, true},
          {:majority, 2, false},
          {{:minimum, 2 / 3}, 3, true},
          {{:minimum, 0.7}, 3, false}
        ] do
      assert {:ok, report} =
               Suite.run([Map.delete(@row, :output)], @rule,
                 run: runner,
                 trials: n,
                 policy: policy
               )

      assert report.mode == :run
      assert report.passed == expected
      assert report.groups["g"].passes == n - 1
      assert length(Enum.uniq_by(report.rows, & &1.execution_id)) == n

      for row <- report.rows do
        id = Map.take(row, [:id, :trial, :execution_id])
        assert_receive {:called, ^id}
      end
    end

    assert {:ok, %{mode: :rejudge, passed: true}} = Suite.run([@row], @rule, trials: 3)
    refute_received {:called, _}
  end

  test "suite validates all rules before any target call" do
    runner = fn _, _ -> flunk("target called") end

    for opts <- [[trials: 0], [run: :bad], [policy: :skip], [policy: {:minimum, 0}]] do
      assert {:error, _} = Suite.run([@row], @rule, opts)
    end

    for rules <- [[], @rule ++ @rule, [bad: :not_a_rule], [bad: {0, :minimize, 1}]],
        do: assert({:error, _} = Suite.run([@row], rules))

    assert {:error, _} = Suite.run([Map.delete(@row, :output)], @rule)
    bad = %{@row | id: "b", expected: %{checks: %{unknown: 1}}}
    assert {:error, _} = Suite.run([@row, bad], @rule, run: runner)

    assert {:error, _} =
             Suite.run([@row, %{@row | input: "other", metadata: %{trial: 2}}], @rule,
               run: runner
             )

    assert {:ok, %{passed: true}} =
             Suite.run([%{@row | output: "no", expected: %{checks: %{"answer" => 0}}}], @rule)
  end

  test "do not pass a critical failure, empty policy, missing evidence, or an operational error" do
    rows = Enum.map(1..20, &%{@row | id: to_string(&1)})
    {:ok, report} = Suite.run([%{@row | output: "no"} | rows], @rule)
    assert report.totals.passes == 20
    refute report.passed
    assert report.totals.coverage == 1
    {:ok, error} = Suite.run([@row], @rule, run: fn _, _ -> {:error, "private marker"} end)
    assert error.totals.errors == 1
    refute error.passed
    refute JSON.encode!(error) =~ "private marker"
    rule = [policy: {%ToolUseCorrectness{}, :maximize, 1}]
    row = %{@row | expected: %{}, output: %{tool_calls: []}}
    {:ok, empty} = Suite.run([row], rule)
    assert [%{checks: [%{reason: :empty_policy}]}] = empty.rows
    refute empty.passed

    assert {:ok, %{passed: false, totals: %{incomplete: 1}}} =
             Suite.run([%{row | output: %{}}], rule)
  end

  test "scripted judge failures and allowance exhaustion do not pass any" do
    stub =
      Transport.script([
        {:tool, ~s({"score":1,"reasoning":"ok"})},
        {:http_error, 422, %{"error" => %{"message" => "bad reply"}}}
      ])

    {:ok, judge} =
      Rubric.new(:relevance,
        model: Transport.model(),
        request_options:
          Transport.request_options(stub, openai_structured_output_mode: :tool_strict)
      )

    rules = [a: {judge, :maximize, 1}, b: {judge, :maximize, 1}]
    assert {:error, _} = Suite.run([@row], rules)
    {:ok, report} = Suite.run([@row], rules, model_calls: 1, trials: 2, policy: :any)
    refute report.passed
    assert report.budget == 2
    assert report.totals.calls == %{judge: 2}
    assert report.totals.errors == 1
    assert report.totals.incomplete == 1
    assert length(Transport.requests(stub)) == 2
    refute JSON.encode!(report) =~ "test-secret-key"
  end

  test "comparison is order independent, reports missing pairs and rejects incompatible or duplicate records" do
    rows = [@row, %{@row | id: "b"}]
    {:ok, a} = Suite.run(rows, @rule)
    {:ok, b} = Suite.run(Enum.reverse(rows), @rule)
    assert {:ok, %{passed: true, paired: 2}} = Suite.compare(JSON.decode!(JSON.encode!(a)), b)
    assert {:ok, %{missing: 1, passed: false}} = Suite.compare(a, %{b | rows: tl(b.rows)})
    assert {:ok, %{missing: 1, passed: false}} = Suite.compare(%{a | rows: tl(a.rows)}, b)

    for bad <- [
          %{b | rows: b.rows ++ b.rows},
          %{b | rows: [%{}]},
          %{b | rows: []},
          %{b | signature: "changed"},
          %{bad: fn -> nil end}
        ] do
      assert {:error, _} = Suite.compare(a, bad)
    end

    for changed <- [%{@row | input: "new"}, %{@row | expected: "different"}] do
      {:ok, other} = Suite.run([changed], @rule)
      assert {:error, _} = Suite.compare(a, other)
    end

    for versions <- [%{judge: "v2"}, %{rubric: 2}, %{score: 2}] do
      {:ok, other} = Suite.run(rows, @rule, versions: versions)
      assert {:error, _} = Suite.compare(a, other)
    end

    {:ok, other} = Suite.run(rows, answer: {%Check{kind: :equal, value: "yes"}, :minimize, 1})
    assert {:error, _} = Suite.compare(a, other)
  end

  test "aggregate trials per case before intervals and handle minimized regressions" do
    rule = [latency: {&Function.identity/1, :minimize, 10}]

    data =
      for i <- 1..30,
          n <- 1..if(i == 1, do: 3, else: 1),
          do: %{@row | id: to_string(i), output: 1, metadata: %{trial: n}}

    {:ok, left} = Suite.run(data, rule)

    {:ok, right} =
      Suite.run(Enum.map(data, fn r -> if r.id == "1", do: %{r | output: 4}, else: r end), rule)

    {:ok, report} = Suite.compare(left, right)
    refute report.passed
    assert length(report.regressions) == 3
    assert %{cases: 30, trials: 32, mean: 0.1, interval_95: [lo, hi]} = report.metrics["latency"]
    assert lo < 0.1 and hi > 0.1
  end

  test "host evidence ties on the answer and detects the missed lookup in either direction" do
    rules = [
      answer: {%Check{kind: :equal, path: [:response], value: "open"}, :maximize, 1},
      attempts: {%ToolUseCorrectness{}, :maximize, 1},
      completed: {%ToolSuccess{}, :maximize, 1}
    ]

    [guess, verified] =
      for name <- ["guess", "verified"] do
        {:ok, [raw]} =
          Suite.load(
            Path.expand(
              "../../examples/04_eval/04_07_agent_evidence/fixtures/#{name}.jsonl",
              __DIR__
            )
          )

        {:ok, row} = Tune.AgentTrace.parse(raw)
        row
      end

    {:ok, a} = Suite.run([guess], rules)
    {:ok, b} = Suite.run([verified], rules)
    {:ok, c} = Suite.run([put_in(verified.output.tool_calls, nil)], rules)
    assert b.passed and not a.passed
    assert b.totals.calls == %{}
    assert {:ok, %{passed: true, metrics: metrics}} = Suite.compare(a, b)
    assert metrics["answer"].mean == 0
    assert metrics["completed"].mean == 1
    assert metrics["attempts"].mean == 0.25
    assert metrics["attempts"].interval_95 == nil
    assert {:ok, %{passed: false, regressions: [_, _]}} = Suite.compare(b, a)
    assert {:ok, %{passed: false, incomplete: 1}} = Suite.compare(b, c)
  end

  test "incomplete live evidence cannot pass and only scalar source references survive" do
    rule = [tool: {%ToolSuccess{}, :maximize, 1}]

    row = %{
      @row
      | expected: %{required_tools: ["lookup"]},
        metadata: %{turn_id: "saved", execution_id: "source"},
        output: %{tool_calls: [%{name: "lookup", status: "ok"}]}
    }

    {:ok, report} = Suite.run([row], rule)
    assert [%{source_execution_id: "source", turn_id: "saved"}] = report.rows

    for complete <- [true, false] do
      runner = fn _, _ ->
        {:ok, row.output, %{turn_id: %{raw: "marker"}, evidence_complete: complete}}
      end

      {:ok, live} = Suite.run([row], rule, run: runner)
      assert live.passed == complete
      assert [%{source_execution_id: nil, turn_id: nil}] = live.rows
      refute JSON.encode!(live) =~ "marker"
    end
  end
end
