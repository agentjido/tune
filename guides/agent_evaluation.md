# Agent evaluation and ExUnit

Use Tune with a function or saved results. The host owns identity, access
checks, tools, execution, redaction and any decision to deploy. Tune has no
dependency on Jido or Jidoka.

## Check a saved answer

```elixir
alias Tune.Scores.{Check, ToolSuccess, ToolUseCorrectness}

rules = [
  answer: {%Check{kind: :equal, path: [:response], value: "open"}, :maximize, 1},
  attempts: {%ToolUseCorrectness{}, :maximize, 1},
  completed: {%ToolSuccess{}, :maximize, 1}
]

{:ok, [raw]} = Tune.Suite.load("ticket.jsonl")
{:ok, row} = Tune.AgentTrace.parse(raw)
{:ok, report} = Tune.Suite.run([row], rules)
assert report.passed
```

The test author supplies a stable case ID, inputs and expected checks.
Only send `input` to the target. Here is one complete version 1 row.
Write one JSON object per line for JSONL.

```json
{"id":"T-1","input":{"task":"Find ticket","user_input":"T-1"},"expected":{"response":"open","outcome":"open","required_tools":["lookup"]},"output":{"response":"open","status":"completed","tool_calls":[{"seq":3,"name":"lookup","call_id":"call-1","round":1,"status":"ok","duration_ms":3}]},"metadata":{"format_version":1,"agent_id":"ticket","definition_version":"2","session_id":"s-1","turn_id":"t-1","trial":1,"execution_id":"e-1","evidence_complete":true}}
```

Use `Tune.AgentTrace.parse/2` at the host boundary before writing a row.
It rejects duplicate atom and string forms, invalid identifiers, out-of-order
sequences, more than 128 attempts and rows larger than 64 KiB. It drops
unknown fields and drops arguments by default. Use `arguments: true` only
with an authorized source and redacted argument maps. Keep private data
out of allowed text, errors, topics, IDs and arguments. Keep host usage in
a separate record keyed by execution ID. The score report contains Tune
charges. Never serialize a raw evaluation as a public report.

A verified empty list means no attempts. An absent list, incomplete trace or
denied read makes tool evidence unavailable. Set `evidence_complete` to false
if evidence is missing or truncated. A failed attempt satisfies name presence.
`ToolSuccess` separately counts required successful calls with statuses
`"ok"`, `"success"` or `"completed"`. Missing status is an input error.
Only mark an action successful after checking the host result.

## Convert a Jidoka Turn in the host

Jidoka owns this code. For a headless test, pin the definition version and use
a fresh request ID for each trial and revision. Save the ID before execution.
Use the same ID with exactly the same input only for recovery. Hold an unknown
outcome until recovery succeeds. Do not repeat the operation with a new ID.

After `Jidoka.run/3`, verify the observed definition version against the pin.
A completed response cannot establish which tools ran. In the authorized
host, read `Jidoka.Runtime.headless_trace/2` for the same Agent and Session.
The following host function converts only the tool evidence. This example
assumes the host already checked authorization, revision and redaction.
Use the same function for a callback and for a saved export.

```elixir
def evidence(agent, %{"status" => "completed", "session_id" => session,
                       "turn_id" => turn, "output" => answer}) do
  with {:ok, %{agent_id: ^agent, entries: entries}} <-
         Jidoka.Runtime.headless_trace(agent, session) do
    selected = Enum.filter(entries, &(&1.turn_id == turn))
    calls =
      for e <- selected, e.kind == "ai_tool_attempt" do
        e
        |> Map.take([:seq, :name, :status, :duration_ms])
        |> Map.merge(Map.take(e.details, [:call_id, :round]))
        |> Map.reject(fn {_, v} -> is_nil(v) end)
      end

    outcomes = Enum.filter(selected, &(&1.kind == "ai_request_outcome"))
    complete =
      case outcomes do
        [%{status: "completed", details: %{action_calls: n}}] -> n == length(calls)
        _ -> false
      end

    {:ok, %{response: answer, status: "completed", tool_calls: calls}, complete}
  end
end
```

Retain repeated calls. Count the attempt once and omit result events.
A tool name or excerpt cannot prove the arguments. Map older `tool_attempts`
into `output.tool_calls` once. Carry the completeness flag to the row.
Return an input error for a denied trace if the host cannot export the row.
For a suite runner, return `{:ok, output, %{turn_id: turn, evidence_complete: complete}}`.
For a plain `Tune.new/2` callback, keep `evidence_complete` with the output
and remove unavailable calls. A host reviewer can find the failing Turn from `report.rows` using `turn_id`,
case ID, trial, metric, status, score and reason.

For Chat, use authorized `Jidoka.read_turn_history/3` or the granted
`chat.turns.read` operation. Continue with both sequence and text cursors.
Keep a split entry together. Check room scope on each read. An excerpt
alone cannot prove tool completion. Keep bindings, storage and credentials
inside the host.

## Move an archived agent case

Map a trusted legacy refund record as follows. The source here has a
single redacted input, expected outcome and rubric. Supply `metadata`
from the actual execution. Do not infer completeness from missing spans.

```elixir
calls =
  for %{"type" => "tool_call"} = span <- sample["trace"] do
    %{name: span["name"], call_id: span["id"], status: span["status"]}
  end

row = %{
  id: sample["id"],
  input: %{task: sample["task"], user_input: JSON.encode!(sample["input"])},
  expected: Map.merge(sample["expectations"], %{
    outcome: JSON.encode!(sample["expected_outcome"]),
    rubric: sample["rubrics"]["policy"]
  }),
  output: %{response: sample["final_response"], status: status, tool_calls: calls},
  metadata: metadata
}
{:ok, saved} = Tune.AgentTrace.parse(row)
```

Use lists of names for `required_tools`, `forbidden_tools` and `tool_order`.
Required names consume occurrences. Order is a subsequence. `max_tool_calls`
must be a nonnegative integer. Omit it for no maximum. Invalid maxima now
return an input error. Each of the four checks has weight 1/4. Omitted checks
pass. An empty policy still scores 1 for compatibility and blocks the suite.
For `Tune.Scores.TaskSuccess.new/1`, supply an explicit judge and an expected
outcome. The judge sees task, user input, outcome, response, status, optional
rubric, errors and a compact timeline with a count. Input is capped at 32 KiB.
A judge result cannot override a failed required rule.

## Repeat and compare

```elixir
{:ok, result} =
  Tune.Suite.run(cases, rules,
    run: fn input, identity -> host.run(input, identity) end,
    trials: 3,
    policy: :majority,
    versions: %{score: "1", judge: "1", rubric: "1"},
    model_calls: 2
  )

assert result.passed
{:ok, diff} = Tune.Suite.compare(previous, result)
assert diff.passed
```

The runner receives the input and a fresh identity with `id`, `trial` and
`execution_id`. Replay retains the original ID as `source_execution_id`. It can return output, `{:ok, output, %{turn_id: id}}` or
`{:error, reason}`. The host must enforce its target budget. Tune caps
model-backed checks at cases times trials times the per-trial allowance.
A repeated saved output has mode `:rejudge`. It supplies no evidence of
independent target runs.

Policies are `:all`, `:any`, `:majority` and `{:minimum, fraction}` in (0, 1].
A tie fails majority. An operational error or missing evidence blocks every
policy. A quality failure counts against the selected pass rule. Every
case must pass. Inspect `totals`, `groups` and `cases`, then the row checks for
the reason and threshold. Do not use an aggregate mean as the release rule.

Save reports as JSON. Compare trusted reports with identical score contracts.
Use explicit versions for callback code, judge settings or rubric revisions.
The comparison ignores row order, rejects duplicate case and trial pairs,
and requires matching input and reference fingerprints. A missing pair,
an incomplete pair or a regression blocks acceptance. Raw deltas are right
minus left. Each case gets equal weight after averaging its paired trials.
The approximate 95% normal interval requires at least 30 paired cases.
An interval does not establish judge calibration.

## Deterministic assertions

The [Tribunal 3.1.0 guide](https://hexdocs.pm/tribunal/3.1.0/readme.html)
is the workflow reference. Use ordinary functions and ExUnit assertions.
`Tune.Suite.load/1` accepts a JSON array or JSONL. Each row needs `id`,
`input` and `expected`. Supply `output` for replay. Optional `expected.checks`
maps known rule names to numeric thresholds. Treat dataset thresholds as
trusted test policy. The host can convert CSV or YAML to the same maps.
Never evaluate dataset strings as code.

Use `%Tune.Scores.Check{kind: kind, value: value, path: path}`. Paths use
keys and zero-based indexes. An atom key can select its JSON string form.
Missing fields are input errors.

| Kind | Value |
| --- | --- |
| `:equal`, `:json` | Exact expected value. JSON decodes a text response before path selection. |
| `:contains_any`, `:contains_all`, `:contains_none` | Nonempty list of text fragments |
| `:prefix`, `:suffix`, `:regex` | Text or a regex compiled in trusted code |
| `:graphemes`, `:words` | Inclusive `{minimum, maximum}`. Words use whitespace. |
| `:edit_distance` | `{target, maximum}` for grapheme Levenshtein distance, up to one million cells |
| `:latency_ms` | Inclusive upper bound on an observed duration in milliseconds |

See the [score reference](score_reference.md) for correctness, semantic
similarity, goal, topic and safety scores. The same metrics work with
`Tune.score/4` for search. Select on validation data. Run `Tune.compare/3`
on unseen cases and check every required measure, cost and paired count.
Keep the original artifact, reader and pinned revision for rollback.
Restore those originals without rerunning tools. For ambiguous version 1
schemas, re-export from trusted original program definitions and values.

## Improve one host instruction

Keep execution in the host. Supply a two-argument runner and a separate
ReqLLM proposal configuration. The following study assumes redacted cases,
a safe replay environment, and a host that enforces its own budget.

```elixir
study =
  Tune.new(%{instruction: "Answer the question."}, run: runner, proposal: proposal)
  |> Tune.data(train: train, validation: validation, test: test)
  |> Tune.score(:lookup, %Tune.Scores.ToolSuccess{})
  |> Tune.search(:gepa,
    parameter: :instruction,
    objective: "Verify ticket status with the lookup tool.",
    max_iterations: 3
  )
  |> Tune.limit(seed: 42, model_calls: 8)

{:ok, report} = Tune.verify(study)
```

The search can change only the named text field. It evaluates the original
and proposed instruction on a training batch before it admits a candidate
to validation. Use a custom score that returns `%{score: number, feedback: text}`
to send a short reason to the proposal model. Check that the objective,
instruction and selected score feedback are safe to send. Tune omits raw
cases, traces, other score feedback and host output from the proposal.
A managed call limit covers proposals and managed judges. A host callback
can run many times. Never use it to repeat production side effects.

## Import tool evidence from ATIF

Use `Tune.AgentTrace.from_atif(trace, row, statuses)` with a decoded
ATIF-v1.8 JSON map. Supply the same authorized case and metadata as for
`parse/2`, including a matching session ID. Set the response and status in
`row.output` and omit tool calls. Tune reads only current calls and matches
each to its observation by ID in the same step. The supported export uses
`extra.terminal_event` and `extra.outcome`. See the
[ATIF export contract](https://imp.hexdocs.pm/Imp.Trajectory.html).

```elixir
statuses = %{"run-1:4" => "error", "run-1:7" => "ok"}
{:ok, saved} = Tune.AgentTrace.from_atif(trace, row, statuses)
```

Only supply an outcome after the host has verified it. A returned result
alone cannot establish success. Unknown outcomes, missing results, capture
gaps and unfinished runs leave evidence incomplete. Refused and unsent
attempts earn no success credit. Conflicting evidence is invalid. Tune
discards copied context, raw arguments, reasoning, messages and tool result
content. The host must authorize and redact the supplied row and identifiers.

The importer accepts at most 512 steps, 128 current calls and 1 MiB of
decoded data measured by Erlang external size. The resulting agent row must
fit the existing 64 KiB limit. This is a tool evidence reader for the
specified fields. It does not reconstruct an agent or run tools.
