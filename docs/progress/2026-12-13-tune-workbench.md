# Tune Workbench review

## Scope

The Workbench runs on the local loopback interface. Phoenix Playground stays
optional. Tune keeps studies, runs, recent comparison links, and artifacts in
memory. A restart clears them. The package includes the compiled stylesheet.
There is no new Elixir dependency or required JavaScript build at startup.

Read [the Workbench guide](../../guides/ui.md) for setup, case formats,
registered recipes, and the checks you can run without a provider.

## Review path

1. Start a clean local session with `mix tune.ui --port 4101 --no-open`.
   Open the local address in the Codex in-app browser.
2. On Home, select **Compare agent runs**. Check `T-6-lookup`. Both sides
   answer `open`. Only the right side records a successful lookup. The
   scripted Baseline, Grid, and GEPA revisions pass 30, 60, and 90 of 90
   trials. Tune computes these scores from saved traces.
3. Use the case filter, arrow keys, trial selector, Checks, Raw data, and
   Matrix. Open a trial and reload the page. Resume the comparison from
   the study. Reversing the two evaluations in Experiments shows regressions.
   No agent or model needs to run.
4. On Home, open **Ticket routing**. Try risk 52 at thresholds 50 and 60.
   Run the search. Compare the result with the baseline on a selected split.
   For an independent verification exercise, use a fresh copy of the example.
   The verification selects 60 and tests that threshold alone. Check
   the artifact download and the learned value.
5. Open **Saved responses**. Run the default offline example and filter
   the result to the failed answer. A blank saved-response study defaults
   to model judges. Select a local metric before running it offline.
6. Open **Grounded QA**. Change the adapter, instructions, input and label.
   Render the prompt and add the case to training. Check that the target
   settings did not change. Stop before starting a model run.

## Local checks

| Check | Result |
| --- | --- |
| `mix test --cover --warnings-as-errors --seed 911766` | 452 passed, 93.78% line coverage |
| `mix test.examples --warnings-as-errors` | 58 offline examples passed |
| `mix quality` | Formatting, compilation, strict Credo, and Dialyzer passed |
| `mix docs` and `bash .github/scripts/check-docs.sh` | Generated docs and example links passed |
| `sh scripts/build-workbench-css.sh` | Two consecutive builds had the same SHA-256 digest |
| `git diff --check` | Passed |

The in-app browser checks covered the case inspector, saved evaluations,
case import errors, JSONL recovery, local scoring, search, verification,
JSON download, model catalog filters, and an XML prompt preview. At 1280 × 720,
the initial lookup trace fits without page scrolling. At 715 pixels, the
comparison retains the sidebar. The phone layout stacks both results.

The Elixir tests use scripted provider responses where a model is needed.
The browser checks made no live provider requests. The support example
uses fixed traces. It measures replay behavior and does not measure actual
optimizer performance.

## Stylesheet maintenance

Run `sh scripts/build-workbench-css.sh` from the repository root after
changing Tailwind classes or daisyUI components in `lib/tune/ui`.
The script installs pinned build tools in the ignored `tmp/workbench-css`
directory if needed. Include the resulting `priv/tune.css` with the source
changes. Starting the Workbench needs neither npm nor a CSS CDN.
