# Local Workbench

Use the optional Workbench to inspect agent traces, score saved answers,
preview prompts, and search for a better target. Each study owns its target,
cases, and scoring rules. A run records the evidence from one operation.

The Workbench listens on `127.0.0.1` and keeps its state in memory. The
examples below run offline unless you start a model evaluation, a model search,
or a retrieval judge. Keep credentials in your host application.

## Install and start

Tune declares Phoenix Playground as an optional dependency. Add
`{:phoenix_playground, "~> 0.1.9"}` next to `{:tune, "~> 0.5.0"}` in your
project's `deps/0`. A project that does not use the workbench does not need
Phoenix.

Fetch the dependencies and start the Workbench.

```sh
mix deps.get
mix tune.ui
```

The task prints `Tune workbench is available at http://localhost:4000` and
opens a browser. Use the following command to set a port and open the page yourself.

```sh
mix tune.ui --port 4100 --no-open
```

Stop the workbench with `Ctrl+C` twice. Stopping the VM discards every study
and run.

## Inspect an agent decision

1. On **Home**, select **Compare agent runs**. Tune replays 30 support
   cases with three trials per case for each of three saved revisions.
   The Baseline, Grid, and GEPA names identify scripted examples.
   This demonstration does not train an agent or run a search.
2. Open **T-6-lookup**. Both answers say `open`. The baseline did not call
   the required tool. The GEPA trace includes a successful lookup. Across
   the 90 trials, Baseline passes 30, Grid passes 60, and GEPA passes 90.
3. Select **Checks** to inspect the reference, tool rules, and scores.
   Select **Raw data** for the recorded input, expected result, output,
   and scores. Use **Trial** to switch observations.
4. Press `/` to focus the case filter. Use the left and right arrow keys
   outside the form fields to change cases. Use **Matrix** to see the
   results for each trial. Select a case ID to open that trial.
5. Select another revision in the footer. **Run again** scores the stored
   candidate traces again and keeps the same baseline. It does not call
   the original agent.

For your own data, create an **Agent traces** study. Set the revision name
under **Target**. Paste redacted version 1 rows from `Tune.AgentTrace` under
**Cases**. Give each case ID and trial number a unique combination. Include
an expected response or reference, the tool rules, and the recorded call
outcomes. Tune removes tool arguments during import. Review all free text
before import. Missing evidence results in a scoring error.

## Compare saved evaluations

Open **Experiments** and select two evaluations. Tune matches observations by
ID and checks their inputs and expected values. Agent IDs for matching include
the trial number. The recipe, split, metrics, selector, and judge settings must
agree. Different target models are allowed. A missing row stays visible as an
unpaired observation. The report marks the comparison as incomplete.

Use **Regressed** to find cases with worse scores. **Failed** finds candidate
trials that failed a binary check. Continuous scores such as token F1 have no
automatic pass threshold. The filter opens the first matching trial in each
case. **Recent comparisons** retains up to 20 pairs in memory and shows the
four most recent matches for the active filters. **Resume comparison** on
the study opens the last case, trial, and evidence tab for that pair.

## Search and verify a change offline

1. On **Home**, select **Ticket routing**. An Elixir function sends a ticket
   for review when the risk reaches 50. Open **Playground** and try risk 52
   with thresholds 50 and 60. A preview leaves the saved target unchanged.
2. Open **Optimize** and select **Start tuning**. Grid search scores
   thresholds 50, 60, and 70 on validation data. The winning threshold is 60.
   Inspect **Candidate history** and the learned value.
3. Open **Verify** and select **Start verification**. Tune starts a fresh
   search, compares both targets on validation data, and tests only the
   selected target. Use separate inputs and IDs across splits. A tie keeps
   the baseline. The example improves validation accuracy from 0.5 to 1.0
   and scores 1.0 on the two test cases.
4. Use **Inspect validation** to review the decision. Open **Artifacts**
   to compare the learned values and download JSON. Only a verified
   candidate produces a verified artifact. A search can also produce a
   candidate artifact. The Workbench does not deploy changes.

Use **Compare with baseline** on a search report when you want to score
both targets on a chosen split. This runs the targets again. Reserve an
unused test set for final verification.

## Score saved responses

Select **Saved responses** on **Home**. The example uses normalized match
and makes no model calls. Select **Start evaluation**. Two of the three
responses match their references. Use **Row results** to filter by outcome
or ID. Select **Details** to inspect a row.

**Metrics** also offers token F1, faithfulness, and context precision.
Faithfulness and context precision call the configured judge model. A new
blank Saved responses study defaults to both judges. For retrieval scoring,
include `user_input` and `retrieved_contexts` in `input`, the answer in
`output`, and the reference in `expected`.

## Preview a prompt

1. On **Home**, select **Grounded QA**. The **Playground** opens with a
   saved question. Change the instructions, adapter, or input. Select
   **Render prompt** and inspect the messages. This makes no model call.
2. Enter an expected answer before you render a new input. Select
   **Add previewed case to training** to save it. The saved instructions
   stay unchanged. Use **Target** to update the study configuration.
3. Use **Metrics** to select exact match, normalized match, or token F1.
   An optional text assertion records a separate check. The search uses
   the selected objective. Non-text outputs use exact match.
4. Expand **Equivalent pipeline** for code you can use in the same IEx
   session as the Workbench. It builds the pipeline with the previewed
   settings. Run `Tune.UI.start(open_browser: false)` in `iex -S mix` to
   start a Workbench in your IEx session.

The example targets `openai:gpt-4o-mini`. Evaluation, search, comparison
against a search winner, and verification can make real provider requests.
Check the model, data, and call limit before you start.

## Add an offline recipe

A recipe is trusted application code that turns a stored study into a normal
`%Tune{}` pipeline. The browser never sends module names or code. This recipe
chooses the stock level that triggers a reorder. Its runner is plain Elixir,
so it needs no model and no credentials.

```elixir
defmodule MyApp.ReorderRecipe do
  @moduledoc "Chooses the stock level that triggers a reorder."
  @behaviour Tune.UI.Recipe

  @impl true
  def id, do: "reorder_threshold"
  @impl true
  def label, do: "Reorder threshold"
  @impl true
  def description, do: "Choose the stock level that triggers a reorder."
  @impl true
  def default_config, do: %{"threshold" => 5}
  @impl true
  def preview_input(_study), do: {:error, :no_prompt}

  @impl true
  def build(study) do
    pipeline =
      %{threshold: study.config["threshold"]}
      |> Tune.new(run: fn settings, input -> input["stock"] < settings.threshold end)
      |> Tune.data(study.data)
      |> Tune.score(:correct, fn tune_case, reorder? ->
        if reorder? == tune_case.expected["reorder"], do: 1, else: 0
      end)
      |> Tune.vary(threshold: [5, 10, 20])
      |> Tune.search(:grid)

    {:ok, pipeline}
  end
end
```

Register the recipe in `config/dev.exs` with
`config :tune, Tune.UI, recipes: [MyApp.ReorderRecipe]`, then run
`mix tune.ui`. An application that starts the workbench itself can pass
`recipes: [MyApp.ReorderRecipe]` to `Tune.UI.start/1` instead.

## Create the study and add rows

1. Select **New study**. Choose **Reorder threshold** under **Recipe**, name the
   study, and select **Create study**.
2. Open **Cases**. Rows from the JSON editors arrive with string keys, which is
   why the recipe reads `input["stock"]`. Paste these rows into the validation
   editor.

   ```json
   [
     {"id": "v1", "input": {"stock": 3}, "expected": {"reorder": true}},
     {"id": "v2", "input": {"stock": 8}, "expected": {"reorder": true}},
     {"id": "v3", "input": {"stock": 15}, "expected": {"reorder": false}}
   ]
   ```

   Paste these rows into the test editor.

   ```json
   [
     {"id": "t1", "input": {"stock": 2}, "expected": {"reorder": true}},
     {"id": "t2", "input": {"stock": 9}, "expected": {"reorder": true}},
     {"id": "t3", "input": {"stock": 30}, "expected": {"reorder": false}}
   ]
   ```

3. Select **Save data**. Each split accepts up to 1,000 rows. **Saved cases** lists what the study stored.

## Evaluate the baseline

Open **Runs**, choose the test split, and select **Start evaluation**.
The default threshold is 5. The selected score is 0.6667. Two of the
three rows match.

The report shows the status, score, model calls, tokens, and stop reason.
The metric table gives the mean and coverage for `correct`. Open **Details**
for row `t2` to inspect its input, expected value, output, and scores.
Model runs also show response text and errors when available. **Run evidence**
lists the study, recipe, split, row counts, fingerprints, scores, and models.

Row `t2` scores zero. Stock 9 is above the threshold of 5, so the baseline
does not reorder.

## Tune and compare on held-out rows

1. Open **Optimize** and select **Start tuning**. The grid search scores each
   threshold on the validation rows and selects `10`.
2. On the completed search report, find **Compare with baseline**. Choose
   `test` under **Dataset split** and submit.

The comparison runs the original configuration and the winner on the same
test rows. Its report shows calls and tokens for each side, then a metric
table with the baseline mean, winner mean, change, scored pairs, and
improved, regressed, tied, error, and unpaired counts.

```text
correct  maximize  0.6667  1.0  0.3333  3/3  1  0  2  0  0
```

The row table shows that `t2` improved and `t1` and `t3` tied. Open
**Outputs** on a row, or select **Inspect cases** for the full comparison.

## Download the artifact

When a limit stops a search early, the workbench shows **partial** and the
stop reason. You can compare a partial winner. The comparison keeps a warning
about the source search even if both evaluations finish.

The completed search report has a **Candidate artifact** section. Select **Download
JSON** to save `<run id>.json`. The file holds the learned values, run
provenance, and a fingerprint of the target it was tuned for. The download is
one line of compact JSON. The following example uses extra space for clarity.

```json
{
  "parameters": {
    "threshold": 10
  },
  "provenance": {
    "best": {
      "coverage": 1.0,
      "eligible": true,
      "id": "1",
      "mean": 1.0,
      "name": "correct",
      "selected_score": 1.0
    },
    "calls": {},
    "complete": true,
    "datasets": {},
    "kind": "generic",
    "models": {},
    "optimizer": ":grid",
    "seed": null,
    "settings": {},
    "source": "Tune.tune/1",
    "stop_reason": "completed",
    "usage": {
      "input": 0,
      "output": 0,
      "total": 0
    }
  },
  "target_fingerprint": "174a7a9230ee2dc4e929105f283c57f8838c2c98d19b95b74f68b6c21ded1b19",
  "version": 1
}
```

Save the artifact before you stop the VM. Nothing in the workbench survives a
restart. Load it later with `Tune.Artifact.decode/1` and `Tune.load/2`. See
[Artifacts](artifacts.md).

## Check the recipe without the browser

The workbench runs ordinary Tune calls. You can check a recipe in a test or
IEx by building the same pipeline from a `Tune.UI.Study` value.

```elixir
rows = fn list ->
  for {id, stock, reorder?} <- list,
      do: %{"id" => id, "input" => %{"stock" => stock}, "expected" => %{"reorder" => reorder?}}
end

study = %Tune.UI.Study{
  id: "reorder",
  name: "Reorder",
  recipe: "reorder_threshold",
  config: MyApp.ReorderRecipe.default_config(),
  data: %{
    validation: rows.([{"v1", 3, true}, {"v2", 8, true}, {"v3", 15, false}]),
    test: rows.([{"t1", 2, true}, {"t2", 9, true}, {"t3", 30, false}])
  }
}

{:ok, pipeline} = MyApp.ReorderRecipe.build(study)
{:ok, result} = Tune.tune(pipeline)
{:ok, comparison} = Tune.compare(pipeline, result, split: :test)

IO.inspect(result.best.parameters, label: "winner")
IO.inspect(Enum.sort(comparison.metrics.correct.counts), label: "test rows")
```

```text
winner: %{threshold: 10}
test rows: [improved: 1, tied: 2]
```

## Work with your own data

- **Studies** lists all studies in this session. Open a study to see its
  target, cases, metrics, playground, and runs. Search and verification
  are available for tunable targets.
- **Datasets** shows each study and the number of cases per split. Use
  **Copy study** to reuse the settings and data. A copy has its own run
  history. The editor accepts a JSON array or one JSON object per line.
  Each split can contain up to 1,000 rows.
- **Settings** lists the registered recipes and checks the local ReqLLM
  configuration and model catalog. The scan makes no model calls and
  displays no credential values. Select **Use in study** to start a study
  with a model.

The Workbench has no accounts or shared storage. Keep it on the loopback
interface. It serves its compiled Tailwind and daisyUI styles locally.
The host application supplies its ReqLLM configuration for model calls.
Download any artifacts you need before you stop the VM.

## Inspect earlier candidates

Open **Candidate history** on a search run to see the last 50 candidates
and their validation scores. The total count includes earlier candidates.
The **Artifacts** page compares each saved result with the previous one
in that study. It lists changed parameter names and links to the earlier
run. An incompatible target contract stops the comparison. Use
`Tune.Artifact.diff/2` for the same check in application code. This compares
learned values only. Compare scores separately on the same data and metrics.
