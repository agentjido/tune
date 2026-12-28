# Tune

[![Hex.pm](https://img.shields.io/hexpm/v/tune.svg)](https://hex.pm/packages/tune)
[![Hex Docs](https://img.shields.io/badge/hex-docs-lightgreen.svg)](https://hexdocs.pm/tune/0.6.0/)
[![CI](https://github.com/agentjido/tune/actions/workflows/ci.yml/badge.svg)](https://github.com/agentjido/tune/actions/workflows/ci.yml)
[![License](https://img.shields.io/hexpm/l/tune.svg)](https://github.com/agentjido/tune/blob/main/LICENSE)
[![Ecosystem](https://img.shields.io/badge/ecosystem-jido.run-0ea5e9.svg)](https://jido.run/ecosystem)
[![Discord](https://img.shields.io/badge/discord-join-5865F2.svg?logo=discord&logoColor=white)](https://jido.run/discord)

Tune is an evaluation and search library for Elixir developers who change
settings, models or LLM prompts and need proof the change helped. You give it
a function or LLM program, labeled cases and a score. Tune measures the current
version, searches for a better one, checks the winner on held-out cases and
exports what it learned as JSON.

Tune is a standalone library and does not require Jido. It sends model calls
through [ReqLLM](https://hexdocs.pm/req_llm/), and Jido applications evaluate
agents by passing a run function.
[Documentation](https://hexdocs.pm/tune/0.6.0/) · [Jido ecosystem](https://jido.run/ecosystem)

> **Status:** Tune 0.6.0 is a pre-1.0 beta. Adopt it with `{:tune, "~> 0.6.0"}`,
> because a minor release can change the API. Users of earlier releases should
> upgrade. See [Versions and support](#versions-and-support).

## Why Tune?

Changing a threshold, a model setting or a prompt is easy. Knowing whether the
change made things better is hard. A script that tries a few inputs by hand
overfits to those inputs, and DSPy-style prompt optimizers usually mean running
Python next to your Elixir application. Tune gives you one Elixir workflow:
measure, search, compare on cases the search never saw, and save the result.

- **Any Elixir value can be tuned.** Grid search a config map in the
  [Quick start](#quick-start), or evolve an arbitrary value with your own
  operators in [Evolve any Elixir value](#evolve-any-elixir-value-with-genetic-search).
- **A winner ships only with evidence.** `Tune.verify/1` rejects leaked test
  inputs and keeps the baseline on a tie. See
  [Ship a setting only when it wins](#ship-a-setting-only-when-it-wins).
- **Existing outputs can be scored.** Score saved answers and agent tool calls
  without rerunning them. See [Score saved answers](#score-saved-answers-without-rerunning-them)
  and [Gate an agent on tool-call evidence](#gate-an-agent-on-tool-call-evidence).
- **Prompts are tuned in native Elixir.** Preview the exact prompt, then search
  demonstrations or instructions under an explicit call budget. See
  [Preview a prompt](#preview-the-exact-prompt-before-any-model-call) and
  [Tune few-shot demonstrations](#tune-few-shot-demonstrations-with-a-live-model).
- **Learned values are portable.** Results export as versioned JSON that holds
  no code or credentials, and load into fresh application code. See
  [Artifacts](https://hexdocs.pm/tune/0.6.0/artifacts.html).

## Installation

Tune requires Elixir 1.18 or later. Add it to `deps/0` in `mix.exs`:

```elixir
def deps do
  [
    {:tune, "~> 0.6.0"}
  ]
end
```

Run `mix deps.get`. Studies of plain Elixir functions need nothing else. LLM
programs call a model through ReqLLM, which needs that provider's
credentials, such as `OPENAI_API_KEY`.

## Quick start

This example picks a review threshold for a ticket router. It runs offline and
needs no model or credentials. Save it as `quickstart.exs` in your project and
run `mix run quickstart.exs`.

```elixir
route = fn config, risk ->
  if risk >= config.review_at, do: :review, else: :standard
end

validation = [
  %{id: "v1", input: 40, expected: :standard},
  %{id: "v2", input: 55, expected: :standard},
  %{id: "v3", input: 61, expected: :review},
  %{id: "v4", input: 80, expected: :review}
]

test = [
  %{id: "t1", input: 34, expected: :standard},
  %{id: "t2", input: 52, expected: :standard},
  %{id: "t3", input: 64, expected: :review},
  %{id: "t4", input: 90, expected: :review}
]

study =
  Tune.new(%{review_at: 50}, run: route)
  |> Tune.data(validation: validation, test: test)
  |> Tune.score(:accuracy, fn row, decision ->
    if decision == row.expected, do: 1, else: 0
  end)
  |> Tune.vary(review_at: [50, 60, 70])
  |> Tune.search(:grid)

{:ok, result} = Tune.tune(study)
IO.inspect(result.value)
#=> %{review_at: 60}

{:ok, report} = Tune.compare(study, result, split: :test)
IO.inspect(Map.take(report.metrics.accuracy, [:baseline_mean, :challenger_mean, :status]))
#=> %{status: :improved, baseline_mean: 0.75, challenger_mean: 1.0}

{:ok, artifact} = Tune.dump(result)
{:ok, json} = Tune.Artifact.encode(artifact)
{:ok, saved} = Tune.Artifact.decode(json)
IO.inspect(Tune.load(saved, %{review_at: 50}))
#=> {:ok, %{review_at: 60}}
```

The grid search tried 50, 60 and 70 on the validation cases and picked 60.
`Tune.compare/3` then ran the original and the winner on the test cases, which
the search never saw, and paired the scores by case ID. The winner routes
ticket `t2` correctly where the original did not. The last block saves the
winner as JSON and loads it into a fresh copy of your configuration.

## How a study runs

A study is a plain `%Tune{}` value. Builder calls describe the work, and only
the run functions do it:

```text
Tune.new(target, run: fun)   or   Tune.new(program, model: config)
  |> Tune.data(train: ..., validation: ..., test: ...)
  |> Tune.score(name, scorer)
  |> Tune.vary(field: choices) |> Tune.search(strategy, opts)
  |> Tune.limit(evaluations: ..., model_calls: ..., seed: ...)
          |
          v
Tune.evaluate(study, split)    -> %Tune.Evaluation{}  one target on one split
Tune.tune(study)               -> %Tune.Result{}      search, chosen on validation
Tune.compare(study, result,    -> %Tune.Comparison{}  original vs winner, paired
             split: :test)                            by case ID
Tune.verify(study)             -> report map          search, recheck, test once
          |
          v
Tune.dump/1 or Tune.dump_verified/1 -> %Tune.Artifact{} -> JSON -> Tune.load/2
```

The pieces:

- **Target**: the value being measured. It is a config map or any Elixir term
  with a `run:` function, or a typed LLM program that implements
  `Tune.Program`.
- **Case**: one `%{id:, input:, expected:}` row. `id` pairs rows across runs.
- **Split**: `train`, `validation` and `test` sets that you name. Tune never
  splits data for you. Searches choose on `validation`, demonstration
  strategies learn from `train`, and `test` stays held out.
- **Score**: a named function or score struct that turns one output into a
  number. With several scores, `Tune.select/2` picks the objective.
- **Strategy and limits**: how candidates are proposed, and the evaluations,
  model calls, time and seed that bound the run. A strategy that calls a model
  needs an explicit `model_calls` limit.
- **Result and artifact**: a result holds every evaluated candidate and the
  winner. An artifact keeps only the learned values plus non-secret
  provenance.

A failed case does not stop a run. Tune records it as an error observation,
lowers that score's coverage instead of counting it as zero, and keeps going.

Tune owns prompts, scoring, evaluation, selection, search and artifacts.
ReqLLM owns model resolution, provider transport and retries. Your application
owns tools, side effects, credentials, persistence and deployment.

## Examples

Each example is a complete script that runs against Tune 0.6.0. Save it in
your project and run it with `mix run <file>`. All but the last run offline
with no credentials and write no files.

### Ship a setting only when it wins

`Tune.verify/1` runs the search, scores the original and the candidate again on
validation, keeps the original on a tie, and runs only the selected value on
test. It also rejects a test case whose input already appears in validation.

```elixir
route = fn config, risk -> if risk >= config.review_at, do: :review, else: :standard end

study =
  Tune.new(%{review_at: 50}, run: route)
  |> Tune.data(
    validation: [%{id: "v1", input: 52, expected: :standard}, %{id: "v2", input: 61, expected: :review}],
    test: [%{id: "t1", input: 55, expected: :standard}, %{id: "t2", input: 64, expected: :review}]
  )
  |> Tune.score(:accuracy, fn row, decision -> if decision == row.expected, do: 1, else: 0 end)
  |> Tune.vary(review_at: [50, 60, 70])
  |> Tune.search(:grid)

{:ok, report} = Tune.verify(study)
IO.inspect({report.selected, report.value, report.test.selected_score})
#=> {:candidate, %{review_at: 60}, 1.0}

{:ok, artifact} = Tune.dump_verified(report)
IO.inspect(Tune.load(artifact, %{review_at: 50}))
#=> {:ok, %{review_at: 60}}

{:ok, tied} = study |> Tune.vary(review_at: [70]) |> Tune.verify()
IO.inspect({tied.selected, Tune.dump_verified(tied)})
#=> {:baseline, :keep_baseline}

leaked = Tune.data(study, test: [%{id: "t3", input: 52, expected: :review}])
{:error, error} = Tune.verify(leaked)
IO.inspect(Exception.message(error))
#=> "reused input in test"
```

A threshold of 70 scores the same as 50 on validation, so `dump_verified/1`
returns `:keep_baseline` and nothing is exported. The test score is evidence
for your release decision; it never changes the selection.
[Verify a Search](https://hexdocs.pm/tune/0.6.0/verify-a-search.html) adds a
per-class report.

### Evolve any Elixir value with genetic search

Without `Tune.vary/2`, genetic search treats the whole target as the genome.
You supply `crossover` and `mutate`; Tune supplies selection, elitism, stop
rules and the seeded random state. This run evolves the word `"TUNE"`.

```elixir
letters = ~c"TUNE"
score = fn word -> word |> String.to_charlist() |> Enum.zip(letters) |> Enum.count(fn {a, b} -> a == b end) end

crossover = fn left, right, rng ->
  {cut, rng} = :rand.uniform_s(3, rng)
  {String.slice(left, 0, cut) <> String.slice(right, cut, 4 - cut), rng}
end

mutate = fn word, rng ->
  {position, rng} = :rand.uniform_s(4, rng)
  {letter, rng} = :rand.uniform_s(4, rng)
  chars = List.replace_at(String.to_charlist(word), position - 1, Enum.at(letters, letter - 1))
  {List.to_string(chars), rng}
end

{:ok, result} =
  Tune.new("TTTT", run: & &1)
  |> Tune.data(validation: [:spell])
  |> Tune.score(:matching_letters, score)
  |> Tune.search(:genetic,
    initial_population: ["TTTT", "UUUU", "NNNN", "EEEE"],
    generations: 25, mutation_rate: 1, crossover_rate: 1,
    crossover: crossover, mutate: mutate, target_score: 4
  )
  |> Tune.limit(evaluations: 130, seed: 3)
  |> Tune.tune()

IO.inspect({result.value, length(result.history), result.stop_reason})
#=> {"TUNE", 32, :target_score}
```

The runner `& &1` returns the candidate itself, so the score reads the word.
The search stopped at the target score after 32 of the allowed 130
evaluations, and the same seed repeats the same history. Each candidate in
`result.history` records its generation and parents.
[Evolve a Word](https://hexdocs.pm/tune/0.6.0/evolve-a-word.html) traces the
lineage, and [Delivery Routes](https://hexdocs.pm/tune/0.6.0/delivery-routes.html)
minimizes a score.

### Score saved answers without rerunning them

`Tune.replay/2` builds a study from rows your application already saved, with
`input` and `output` fields. It calls no model and no target code.

```elixir
saved = [
  %{id: "paris", input: "Where is Paris?", output: "France", expected: "France"},
  %{id: "rome", input: "Where is Rome?", output: "Spain", expected: "Italy"},
  %{id: "madrid", input: "Where is Madrid?", expected: "Spain"}
]

{:ok, evaluation} =
  Tune.replay(saved)
  |> Tune.score(:exact, fn row, output -> if output == row.expected, do: 1, else: 0 end)
  |> Tune.evaluate()

summary = evaluation.summaries.exact
IO.inspect({summary.mean, summary.count, Float.round(summary.coverage, 2), evaluation.calls})
#=> {0.5, 2, 0.67, %{}}

for row <- evaluation.observations, do: IO.inspect({row.id, row.status, row.scores})
#=> {"paris", :ok, %{exact: 1}}
#=> {"rome", :ok, %{exact: 0}}
#=> {"madrid", :error, %{}}
```

The `madrid` row has no saved output, so it becomes an error observation and
lowers coverage to two of three instead of scoring zero. Pass a zero-arity
function that streams a JSONL file to replay large logs lazily, as
[Replay JSONL](https://hexdocs.pm/tune/0.6.0/replay-jsonl.html) shows.
[Score Retrieval](https://hexdocs.pm/tune/0.6.0/score-retrieval.html) adds
model-judged faithfulness and context precision.

### Gate an agent on tool-call evidence

`Tune.Suite.run/3` runs required checks on an agent over repeated trials and
reports pass or fail per case. Your runner calls the agent and returns its
answer and tool calls. Here a stand-in agent closes ticket T-2, which the case
forbids.

```elixir
agent = fn %{user_input: ticket}, _trial ->
  lookup = %{seq: 1, name: "lookup_ticket", call_id: "c1", status: "ok"}
  close = %{seq: 2, name: "close_ticket", call_id: "c2", status: "ok"}
  calls = if ticket == "T-2", do: [lookup, close], else: [lookup]
  {:ok, %{response: "open", status: "completed", tool_calls: calls}}
end

expected = %{response: "open", required_tools: ["lookup_ticket"], forbidden_tools: ["close_ticket"]}

cases = [
  %{id: "status-T-1", input: %{task: "Report ticket status", user_input: "T-1"}, expected: expected},
  %{id: "status-T-2", input: %{task: "Report ticket status", user_input: "T-2"}, expected: expected}
]

rules = [
  answer: {fn row, output -> if output.response == row.expected.response, do: 1, else: 0 end, :maximize, 1},
  tools: {%Tune.Scores.ToolUseCorrectness{}, :maximize, 1}
]

{:ok, report} = Tune.Suite.run(cases, rules, run: agent, trials: 2)
IO.inspect(report.passed)
#=> false

for row <- report.rows, check <- row.checks, check.status == :fail do
  IO.inspect({row.id, row.trial, check.metric, check.score})
end
#=> {"status-T-2", 1, "tools", 0.75}
#=> {"status-T-2", 2, "tools", 0.75}
```

Each rule is `{scorer, direction, threshold}`. The tool check scores required,
forbidden and ordered tools plus a call limit, a quarter each, so the forbidden
`close_ticket` call drops T-2 to 0.75 in both trials. In ExUnit, assert
`report.passed`. `Tune.Suite.compare/2` pairs two saved reports by case and
trial to catch regressions.
[Agent Evaluation and ExUnit](https://hexdocs.pm/tune/0.6.0/agent_evaluation.html)
covers saved traces, trial policies and model-judged checks.

### Preview the exact prompt before any model call

A `Tune.Predictor` pairs typed input and output fields with instructions. The
adapter in the model configuration renders the prompt. `Tune.preview/2` shows
that prompt and makes no request, so it needs no key.

```elixir
{:ok, classifier} =
  Tune.Predictor.new(
    signature: [
      instructions: "Classify the support ticket.",
      inputs: [ticket: Zoi.string()],
      outputs: [label: Zoi.enum(["billing", "bug"])]
    ]
  )

{:ok, prepared} =
  classifier
  |> Tune.new(model: [model: "openai:gpt-4o-mini", adapter: Tune.Adapter.Chat])
  |> Tune.preview(%{ticket: "I was charged twice."})

for message <- prepared.context.messages do
  IO.puts("--- #{message.role}")
  IO.puts(Enum.map_join(message.content, "", & &1.text))
end
```

The script prints a `system` message that lists the fields, the allowed
labels and the instructions, then this `user` message:

```text
--- user
[[ ## ticket ## ]]
I was charged twice.

Respond with the corresponding output fields, starting with the field `[[ ## label ## ]]`, and then ending with the marker for `[[ ## completed ## ]]`.
```

Swap in `Tune.Adapter.JSON` with `adapter_options: [mode: :text]`, or
`Tune.Adapter.XML`, to compare formats. A reply that does not match the
output schema fails validation instead of reaching your code.
[Typed Predictors](https://hexdocs.pm/tune/0.6.0/typed-predictors.html)
runs the predictor against scripted replies, and
[Programs](https://hexdocs.pm/tune/0.6.0/programs.html) composes several
predictors.

### Tune few-shot demonstrations with a live model

This example **calls OpenAI and is billed to your key.** It makes about six
`gpt-4o-mini` requests and stops at 20. Set `OPENAI_API_KEY` in your shell
first; ReqLLM reads it from the environment.

```elixir
{:ok, classifier} =
  Tune.Predictor.new(
    signature: [
      instructions: "Classify the support ticket.",
      inputs: [ticket: Zoi.string()],
      outputs: [label: Zoi.enum(["billing", "bug"])]
    ]
  )

ticket = fn text, label -> %{input: %{ticket: text}, expected: %{label: label}} end
model = [model: "openai:gpt-4o-mini", adapter: Tune.Adapter.Chat]

study =
  Tune.new(classifier, model: model, teacher: model)
  |> Tune.data(
    train: [ticket.("I was charged twice.", "billing"), ticket.("The app crashes on login.", "bug")],
    validation: [ticket.("My refund never arrived.", "billing"), ticket.("Export does nothing.", "bug")],
    test: [ticket.("Why is my invoice higher?", "billing"), ticket.("Search shows a blank page.", "bug")]
  )
  |> Tune.score(:correct, fn row, output -> if output == row.expected, do: 1, else: 0 end)
  |> Tune.search(:bootstrap_few_shot, max_bootstrapped_demos: 2, max_labeled_demos: 0, accept_score: 1)
  |> Tune.limit(model_calls: 20)

{:ok, result} = Tune.tune(study)
IO.inspect({length(result.value.demos), result.calls})

{:ok, report} = Tune.compare(study, result, split: :test)
IO.inspect(Map.take(report.metrics.correct, [:baseline_mean, :challenger_mean, :status, :paired_count]))
```

`:bootstrap_few_shot` runs the teacher on the training tickets and keeps the
answers that score 1 as demonstrations. `max_labeled_demos: 0` stops it from
filling empty slots with raw training rows, so the first line prints
`{2, %{teacher: 2}}` when both teacher answers pass. The comparison then runs
the original and the tuned predictor on the two test tickets. Model output
varies, so the means and `status` (`:improved`, `:tied` or `:regressed`) vary
too, but `paired_count` should be 2. If the model calls fail, for example
because the key is missing, the script still finishes: it prints
`{0, %{teacher: 2}}`, then `status: :unpaired` with a `paired_count` of 0,
and each row in `report.rows` holds the error.
[QA Prompts](https://hexdocs.pm/tune/0.6.0/qa-prompts.html) runs MIPROv2
offline with scripted replies.

## Search strategies, scores and model support

This summary covers Tune 0.6.0. The [Search API](https://hexdocs.pm/tune/0.6.0/optimizers.html)
guide lists every strategy with its options, and
[Compatibility](https://hexdocs.pm/tune/0.6.0/compatibility.html) names the
offline lesson that tests each workflow.

**Strategies, grouped by what they change and which models they call:**

- **Values**: `:grid` and `:genetic` search any Elixir value with no model
  calls. Genetic search needs an `evaluations` limit.
- **Demonstrations**: few-shot strategies such as `:labeled_few_shot`,
  `:bootstrap_few_shot` and `:knn_few_shot` pick examples from `train`. The
  bootstrap variants call a teacher model.
- **Instructions**: prompt search such as `:copro`, `:mipro_v2` and `:gepa`
  rewrites instructions with a separate proposal model. `:mipro_v2` searches
  demonstrations at the same time.
- **Declared values**: `:playbook` and `:anything` revise one JSON value that
  your program declares as a `Tune.Parameter`.
- **Ensembles**: `Tune.Ensemble` and `:ensemble` combine programs and vote.

Program strategies change only declared instructions, demonstrations and
parameters. They never change the target model, the adapter or your code.

**Prompt formats:** `Tune.Adapter.Chat` (field markers), `Tune.Adapter.JSON`
(text or structured mode) and `Tune.Adapter.XML`. Adapters render and parse
only. They never retry, repair output or fall back to another format.

**Models:** any model spec ReqLLM accepts. Provider support and transport
belong to ReqLLM; Tune's own tests use scripted ReqLLM replies, not live
providers. A seed controls Tune's choices, not provider output.

**Scores:** your own functions, or built-in scores for classification,
retrieval ranking, claim support and faithfulness, semantic similarity, tool
calls, rubrics and deterministic checks. The
[Score Reference](https://hexdocs.pm/tune/0.6.0/score_reference.html) gives
each formula and how it differs from Ragas 0.4.3.

**Nx and Axon:** a runner can return tensors or models as opaque output, so
Tune can tune a learning rate or layer width. It does not train weights, and
`Tune.dump/1` rejects tensors in learned values.

**Local Workbench:** add `{:phoenix_playground, "~> 0.1.9"}` and run
`mix tune.ui` to inspect agent trials side by side, score saved answers,
preview prompts and verify a search in the browser. See
[Local Workbench](https://hexdocs.pm/tune/0.6.0/ui.html).

## Model configuration and call budgets

A model configuration is a keyword list with `:model`, `:adapter`,
`:adapter_options` and `:request_options`. Pass the target as `:model` to
`Tune.new/2`, with `:teacher` and `:proposal` next to it when a strategy needs
them. The target stays fixed for the whole search. This continues the
few-shot example above with a GEPA instruction search:

```elixir
target = [
  model: "openai:gpt-4o-mini",
  adapter: Tune.Adapter.JSON,
  adapter_options: [mode: :text],
  request_options: [temperature: 0.0]
]

proposal = [model: "openai:gpt-4o", adapter: Tune.Adapter.Chat]

gepa =
  Tune.new(classifier, model: target, proposal: proposal)
  |> Tune.data(train: study.data.train, validation: study.data.validation)
  |> Tune.score(:correct, fn row, output -> if output == row.expected, do: 1, else: 0 end)
  |> Tune.search(:gepa, max_iterations: 4)
  |> Tune.limit(model_calls: 200, concurrency: 4)
```

- **Credentials** stay with ReqLLM: it reads `OPENAI_API_KEY` and other
  provider keys from the environment, or from `api_key` in
  `:request_options`. Artifacts record only the model name, adapter and
  adapter options, and reject an `api_key`.
- **Cost** is bounded by `model_calls`, which covers target, teacher and
  proposal calls together, failed attempts included. Without it, a strategy
  that calls a model returns an error before its first request.
- **Partial results** come back when a limit runs out: the best fully
  evaluated candidate, with `complete?: false`.

[Host Integration](https://hexdocs.pm/tune/0.6.0/host_integration.html) shows
how to run predictors inside your own agent loop.

## When to use something else

- Use [Jido Evolve](https://hex.pm/packages/jido_evolve) when you want ready-made
  genetic operators for each genome type. Tune expects you to write
  `crossover` and `mutate`, and adds held-out checks and artifacts.
- Use DSPy in Python, or [DSPex](https://hex.pm/packages/dspex), which runs
  DSPy from Elixir through a Python bridge, when you need DSPy's exact
  optimizers and random sequences. Tune follows the same workflows natively
  and runs no Python.
- Use plain ExUnit assertions when you check fixed outputs and never search
  for a better setting.

## Documentation

**Get started**

- [Quickstart](https://hexdocs.pm/tune/0.6.0/getting_started.html): tune one
  setting step by step and load the saved JSON.
- [`Tune`](https://hexdocs.pm/tune/0.6.0/Tune.html): the study builder and
  run functions.

**Search and ship**

- [Search API](https://hexdocs.pm/tune/0.6.0/optimizers.html): strategies,
  limits, objectives and verification.
- [Programs](https://hexdocs.pm/tune/0.6.0/programs.html): build typed LLM
  programs from several predictors.
- [Artifacts](https://hexdocs.pm/tune/0.6.0/artifacts.html): what Tune saves
  and checks on load.

**Evaluate and gate releases**

- [Build an Eval Suite](https://hexdocs.pm/tune/0.6.0/build-an-eval-suite.html):
  score a support agent per case with coverage and failed rows.
- [Gate a Release](https://hexdocs.pm/tune/0.6.0/gate-a-release.html): block a
  winner whose critical case regresses.

**Coming from another tool**

- [Compatibility](https://hexdocs.pm/tune/0.6.0/compatibility.html): how DSPy,
  GEPA, Jido Evolve and Axon workflows map to Tune.

The source repository has numbered
[offline examples](https://github.com/agentjido/tune/tree/v0.6.0/examples)
that run with local fixtures or scripted ReqLLM replies. From a checkout, the
[bootstrap QA lesson](https://github.com/agentjido/tune/tree/v0.6.0/examples/01_dspy/01_03_bootstrap_qa)
tunes a question-answering prompt and reports held-out accuracy and model calls.

## Versions and support

- Current release: Tune 0.6.0, installed with `{:tune, "~> 0.6.0"}`. Tune is
  pre-1.0, and versions come from Conventional Commits: a breaking change
  raises the minor version, so the next minor release can break the API.
  That requirement accepts only patch releases of the current minor version.
- Supported: Elixir 1.18 or later (`~> 1.18`). CI tests Elixir 1.18.4 on OTP
  27 and Elixir 1.20.4 on OTP 29.
- Maintenance: features and fixes ship only in new releases from `main`;
  there are no maintenance branches. Security fixes apply to the latest
  release only, so earlier releases get none. Upgrade to the current release.
- Report security issues through
  [GitHub private vulnerability reporting](https://github.com/agentjido/tune/security/advisories/new),
  as the [security policy](https://hexdocs.pm/tune/0.6.0/security.html)
  describes. Release notes are in the
  [changelog](https://hexdocs.pm/tune/0.6.0/changelog.html).

## Community and contributing

- [Join the Jido Discord](https://jido.run/discord) to chat about building AI
  tools with Elixir.
- [Report an issue](https://github.com/agentjido/tune/issues)
- [Contributing](https://github.com/agentjido/tune/blob/main/CONTRIBUTING.md):
  local checks, commit style and the release procedure.

## License

Copyright 2026 Mike Hostetler. Tune is released under the
[Apache-2.0](https://github.com/agentjido/tune/blob/main/LICENSE) license.
