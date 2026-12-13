defmodule Tune.AgentTraceTest do
  use ExUnit.Case, async: true
  alias Tune.AgentTrace
  alias Tune.Case
  alias Tune.Examples.Support.Transport
  alias Tune.Scores.TaskSuccess
  alias Tune.Scores.ToolSuccess
  alias Tune.Scores.ToolUseCorrectness

  @secret "never-send-1395"
  @lookup %{
    seq: 2,
    name: "lookup",
    status: "ok",
    call_id: "opaque",
    arguments: %{id: "T-1"},
    result: @secret
  }
  @failed %{seq: 1, name: "lookup", status: "error"}
  @row %{
    id: "T-1",
    input: %{task: "Find ticket", user_input: "T-1", password: @secret},
    expected: %{required_tools: ["lookup"], outcome: "open", rubric: "Use evidence"},
    output: %{response: "open", status: "completed", tool_calls: [@lookup], raw: @secret},
    metadata: %{
      format_version: 1,
      agent_id: "ticket",
      definition_version: "2",
      execution_id: "execution",
      trial: 1,
      session_id: "session",
      turn_id: "turn",
      evidence_complete: true,
      auth: @secret
    }
  }
  @case %Case{id: "T-1", input: @row.input, expected: @row.expected}
  @verdict %{score: 0.9, success: true, reasoning: "Verified", failure_modes: []}

  defp export do
    step = fn n, id, status ->
      %{
        "source" => "agent",
        "step_id" => n,
        "message" => @secret,
        "tool_calls" => [
          %{
            "tool_call_id" => id,
            "function_name" => "lookup",
            "arguments" => %{"key" => @secret},
            "extra" => %{"outcome" => status}
          }
        ],
        "observation" => %{
          "results" => [
            %{"source_call_id" => id, "content" => @secret, "extra" => %{"outcome" => status}}
          ]
        }
      }
    end

    %{
      "schema_version" => "ATIF-v1.8",
      "session_id" => "session",
      "steps" => [
        Map.put(step.(1, "past", "result"), "is_copied_context", true),
        step.(2, "a", "refused"),
        step.(3, "b", "result")
      ],
      "extra" => %{"terminal_event" => "run_finished"}
    }
  end

  test "ATIF pairs calls with observations, excludes copied history and requires a verified result" do
    row = update_in(@row.output, &Map.delete(&1, :tool_calls))
    assert {:ok, parsed} = AgentTrace.from_atif(export(), row, %{"b" => "ok"})
    assert parsed.metadata.evidence_complete

    assert [%{seq: 1, call_id: "a", status: "error"}, %{seq: 2, call_id: "b", status: "ok"}] =
             parsed.output.tool_calls

    refute JSON.encode!(parsed) =~ @secret
    rules = [lookup: {%ToolSuccess{}, :maximize, 1}]
    assert {:ok, %{passed: true}} = Tune.Suite.run([parsed], rules)
    assert {:ok, failed} = AgentTrace.from_atif(export(), row, %{"b" => "error"})
    assert {:ok, %{passed: false}} = Tune.Suite.run([failed], rules)

    for trace <- [
          export(),
          put_in(export(), ["extra", "terminal_event"], "run_failed"),
          put_in(export(), ["steps", Access.at(2), "observation", "results"], [])
        ] do
      assert {:ok, incomplete} = AgentTrace.from_atif(trace, row)
      refute incomplete.metadata.evidence_complete
      assert {:ok, %{passed: false}} = Tune.Suite.run([incomplete], rules)
    end

    history_only = update_in(export(), ["steps"], &Enum.take(&1, 1))
    assert {:ok, copied} = AgentTrace.from_atif(history_only, row)
    refute copied.metadata.evidence_complete

    gap = put_in(export(), ["extra", "diagnostics"], [%{"unmatched_tool_result" => true}])
    assert {:ok, incomplete} = AgentTrace.from_atif(gap, row, %{"b" => "ok"})
    refute incomplete.metadata.evidence_complete
  end

  test "ATIF rejects ambiguous call identity and conflicting outcomes" do
    row = update_in(@row.output, &Map.delete(&1, :tool_calls))
    call = ["steps", Access.at(2), "tool_calls", Access.at(0)]
    result = ["steps", Access.at(2), "observation", "results"]

    for bad <- [
          nil,
          %{},
          Map.put(export(), "session_id", "another"),
          Map.put(export(), "steps", Enum.reverse(export()["steps"])),
          put_in(export(), call ++ ["tool_call_id"], "a"),
          put_in(export(), call ++ ["extra", "outcome"], "unknown"),
          put_in(export(), result ++ [Access.at(0), "source_call_id"], "z"),
          update_in(export(), result, &(&1 ++ &1)),
          Map.put(export(), "steps", List.duplicate(%{}, 513))
        ] do
      assert {:error, _} = AgentTrace.from_atif(bad, row)
    end

    assert {:error, _} = AgentTrace.from_atif(export(), @row)
    assert {:error, _} = AgentTrace.from_atif(export(), row, %{"a" => "ok"})
    assert {:error, _} = AgentTrace.from_atif(export(), row, %{"c" => "ok"})
    assert {:error, _} = AgentTrace.from_atif(export(), row, [])
  end

  defp judge(stub) do
    {:ok, judge} =
      TaskSuccess.new(
        model: Transport.model(),
        request_options:
          Transport.request_options(stub, openai_structured_output_mode: :tool_strict)
      )

    judge
  end

  defp study(study) do
    study
    |> Tune.score(:tool, %ToolUseCorrectness{})
    |> Tune.score(:completed, %ToolSuccess{})
    |> Tune.evaluate()
  end

  test "JSONL and callback have identical scores for retries, omissions and errors" do
    for {calls, presence, success} <- [
          {[], 0.75, 0.0},
          {[@failed], 1.0, 0.0},
          {[@failed, @lookup], 1.0, 1.0},
          {[@lookup], 1.0, 1.0}
        ] do
      {:ok, row} = AgentTrace.parse(put_in(@row.output.tool_calls, calls))
      jsonl = JSON.encode!(row) <> "\n"
      refute jsonl =~ @secret
      refute jsonl =~ "arguments"
      {:ok, saved} = jsonl |> JSON.decode!() |> AgentTrace.parse()
      {:ok, replay} = study(Tune.replay([saved]))
      assert replay.calls == %{}

      {:ok, live} =
        Tune.new(:target,
          run: fn :target, input ->
            assert input == row.input
            row.output
          end
        )
        |> Tune.data(test: [Map.delete(row, :output)])
        |> study()

      assert [a] = replay.observations
      assert [b] = live.observations
      assert a.scores == b.scores
      assert a.scores == %{tool: presence, completed: success}
      refute inspect(a.metadata) =~ @secret
    end

    assert {:ok, %{output: %{tool_calls: [%{arguments: %{id: "T-1"}}]}}} =
             AgentTrace.parse(@row, arguments: true)
  end

  test "unavailable evidence cannot prove absence or success" do
    for raw <- [
          put_in(@row.metadata.evidence_complete, false),
          put_in(@row.output.tool_calls, nil)
        ] do
      {:ok, row} = AgentTrace.parse(raw)
      assert row.metadata.evidence_complete == false
      {:ok, report} = study(Tune.replay([row]))
      assert [%{status: :error}] = report.observations
    end

    assert {:error, _} =
             ToolSuccess.score(%ToolSuccess{}, @case, %{tool_calls: [%{name: "lookup"}]})

    assert {:error, _} = ToolSuccess.score(%ToolSuccess{}, @case, nil)
  end

  test "validate before export, reject conflicting keys and malformed policies" do
    for bad <- [
          put_in(@row.id, 1),
          put_in(@row.output.tool_calls, [@lookup, @failed]),
          put_in(@row.output.tool_calls, [Map.put(@lookup, "name", "fake")]),
          put_in(@row.output.tool_calls, [1]),
          put_in(@row.output.tool_calls, List.duplicate(@lookup, 129)),
          put_in(@row.output.response, String.duplicate("!", 66_000))
        ] do
      assert {:error, %Tune.Error.Invalid.Input{}} = AgentTrace.parse(bad)
    end

    for invalid <- [-1, 1.5, "1", nil] do
      bad = %{@case | expected: %{max_tool_calls: invalid}}

      assert {:error, %Tune.Error.Invalid.Input{}} =
               ToolUseCorrectness.score(%ToolUseCorrectness{}, bad, @row.output)
    end
  end

  test "legacy refund expectations, duplicate names, order, maximum and empty policy" do
    policy = %{
      required_tools: ["lookup_order", "issue_refund"],
      tool_order: ["lookup_order", "issue_refund"],
      forbidden_tools: ["cancel_order"],
      max_tool_calls: 3
    }

    score = fn rules, names ->
      ToolUseCorrectness.score(%ToolUseCorrectness{}, %{@case | expected: rules}, %{
        tool_calls: Enum.map(names, &%{name: &1})
      })
    end

    assert %{score: 1.0} = score.(policy, ~w(lookup_order audit issue_refund))

    assert %{score: 0.75, details: %{checks: %{required_tools: false}}} =
             score.(%{required_tools: ["x", "x"]}, ["x"])

    assert %{score: 0.25} = score.(policy, ~w(issue_refund lookup_order audit cancel_order))
    assert %{score: 1.0, details: %{empty_policy: true}} = score.(%{}, [])
  end

  test "task judge allows only compact evidence and charges failures" do
    stub =
      Transport.script([
        {:tool, JSON.encode!(@verdict)},
        {:tool, JSON.encode!(%{@verdict | score: 2})},
        {:tool, JSON.encode!(%{@verdict | success: "yes"})},
        {:http_error, 422, %{"error" => %{"message" => "invalid"}}}
      ])

    score = judge(stub)
    assert TaskSuccess.model_calls?(score)

    assert {:error, %Tune.Error.Execution.LimitReached{}} =
             TaskSuccess.score(
               score,
               %{@case | metadata: %{model_call_allowance: 0}},
               @row.output
             )

    assert {:error, _} = TaskSuccess.score(score, @case, %{@row.output | response: ""})

    assert {:error, _} =
             TaskSuccess.score(score, @case, %{
               @row.output
               | response: String.duplicate("!", 33_000)
             })

    assert %{score: 0.9, details: %{success: true}} =
             result = TaskSuccess.score(score, @case, @row.output)

    refute inspect(result.details) =~ @secret

    assert {:error, _, %{calls: %{judge: 1}, judge_calls: [%{usage: usage}]}} =
             TaskSuccess.score(score, @case, @row.output)

    assert is_map(usage)

    for _ <- 1..2,
        do:
          assert(
            {:error, _, %{calls: %{judge: 1}}} = TaskSuccess.score(score, @case, @row.output)
          )

    requests = Transport.requests(stub)
    assert length(requests) == 4
    refute inspect(requests) =~ @secret
    refute inspect(requests) =~ "opaque"
  end

  test "redacted host exports give separate credit for answers, attempts and completion" do
    for {name, attempt, success} <- [
          {"guess", 0.75, 0.0},
          {"failed", 1.0, 0.0},
          {"verified", 1.0, 1.0},
          {"retry", 1.0, 1.0}
        ] do
      path =
        Path.expand("../../examples/04_eval/04_07_agent_evidence/fixtures/#{name}.jsonl", __DIR__)

      {:ok, row} = path |> File.read!() |> JSON.decode!() |> AgentTrace.parse()

      {:ok, report} =
        Tune.replay([row])
        |> Tune.score(:answer, fn example, output ->
          if output.response == example.expected.response, do: 1, else: 0
        end)
        |> study()

      assert [%{scores: %{answer: 1, tool: ^attempt, completed: ^success}}] = report.observations
      assert report.calls == %{}
    end
  end

  test "unknown outcomes and denied attempts cannot become proof of success" do
    assert {:error, _} = AgentTrace.parse(@row, arguments: "true")
    assert {:error, _} = AgentTrace.parse(@row, allow: true)

    for data <- [
          put_in(@row.output.status, "unknown"),
          put_in(@row, [:output, :evidence_complete], false)
        ] do
      {:ok, row} = AgentTrace.parse(data)
      refute row.metadata.evidence_complete
      {:ok, report} = Tune.Suite.run([row], tool: {%ToolSuccess{}, :maximize, 1})
      refute report.passed
      refute JSON.encode!(report) =~ @secret
    end
  end
end
