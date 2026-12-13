# Verified exports and a Jidoka rehearsal

[Plan and acceptance checks](../plans/2026-12-13-tune-release-and-jidoka-pilot.md)

**Decision.** The scripted exercise passed. Keep the production baseline.
There is no measurement of real model quality, provider cost or production latency.

## A. Core checks

At `ec75112`, three new tests failed. The last proposal disappeared when
it consumed the final call. At `1c984eb`, one iteration with a limit of one
or two used one scripted request and selected the same improved instruction.
A second required iteration stopped with the improved candidate in its
partial report. A managed judge could not spend a fourth call. Zero
initial allowance, cancellation, lost accounting and evaluation limits
still stop work.

At `226559c`, `Tune.dump_verified/1` returned `:keep_baseline` for the
losing candidate and the tie. Direct export of the search result still
returned its candidate. Tests covered weighted and minimizing scores,
incomplete evidence, a typed predictor, JSON reload and preservation of
host-only fields. The notebook selected threshold 60 and rejected the
overlap. The small benchmark still used 14 grid and 18 GEPA host runs.

At `dd188bb`, both Elixir 1.18.4/OTP 27 and 1.20.4/OTP 29 passed 426
tests. On Elixir 1.20.5/OTP 29, 306 unit tests covered 91.88% of library
lines. All 58 examples passed. Format, strict compilation, Credo, Dialyzer,
ExDoc and the generated link checks passed. The production dependency
tree excludes Imp, Jido and Jidoka. The local core and optional workbench
consumer checks passed using source and cached Hex dependencies.

## C, D1 and E. Offline results

The [ticket exercise](../../examples/04_eval/04_07_agent_evidence/README.md)
generates 60 cases across six groups. Both searches used a host limit of
80 runs. Grid used 54. GEPA used 78 and one scripted proposal with 15
fixture tokens. Validation completion was 1/3, 2/3 and 1 for the baseline,
grid and GEPA respectively. The choice was fixed before the final comparison.
A repeat export produced identical bytes for both candidate artifacts.
Compare decoded manifest fields because JSON object order can vary.

The host used [Jidoka c9317c47](https://github.com/agentjido/jidoka/commit/c9317c472d885eea4cdc55f3b7d87d3ccfae301b)
in an isolated desktop test database. All 32 existing session and history
tests passed before the fixture change. The pilot ran actual sessions,
turns and a fixture action. Mimic supplied every inference response.
The test checked the prompt in the inference context and the stored
revision for each trial. The 270 unique execution IDs matched the saved
turns. Replay preserved the verdicts.

| Revision | Passed trials | Tool calls | Retries | Cost units per pass | Host p95 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1, baseline | 30/90 | 0 | 0 | 3.50 | 333 ms |
| 2, grid | 60/90 | 60 | 0 | 2.75 | 274 ms |
| 3, GEPA | 90/90 | 75 | 15 | 2.00 | 342 ms |

Each revision ran 105 turns. The cost counts one unit per turn and tool
attempt. Time includes local storage, checks and recovery reads. All three
runs had zero forbidden calls and execution errors. Grid failed the strict
comparison. The GEPA fixture gained 0.667 completion and 0.367 answer
accuracy over 90 matched trials. The approximate 95% completion interval
was 0.495 to 0.838 across 30 case means. The shared templates and scripted
responses limit interpretation to this exercise.

**Plan adjustment.** Jidoka's test profile accepts only agents with an
empty tool list. The fixture needs a lookup tool. It uses
`Jidoka.preview_agent_definition/1` and `Jidoka.revise_agent/3` with the
expected stream version. It checks that only the instruction differs.
The host rejected a mismatched digest, changed model, missing approval
and stale revision. A stale restore failed. A valid restore copied
revision 1 into revision 4 with the tool counter unchanged at 135. A
fresh trial confirmed the original behavior.

## Repeat the external host check

Use a disposable source archive. The Jidoka test resets SQLite tables.
Keep credentials, production storage and real tools out of the copy.
Use Elixir 1.20.5/OTP 29 in both projects. From the Tune root, set
`JIDOKA_SOURCE` to a checkout containing the tested commit. The host needs
its own locked dependencies. The two scripts stay outside Tune's build.

```sh
tune="$PWD"
scratch="$(mktemp -d)"
mkdir "$scratch/host"
git -C "$JIDOKA_SOURCE" archive c9317c472d885eea4cdc55f3b7d87d3ccfae301b | tar -xf - -C "$scratch/host"
MIX_ENV=test mix run docs/progress/agent-evidence/export_pilot.exs "$scratch"
cd "$scratch/host"
MIX_ENV=test mix deps.get
MIX_ENV=test mix test test/jidoka/runtime_session_test.exs test/jidoka/agent_turn_history_test.exs --seed 42
```

In this copy only, set the `fixture/session-reply` action target in
`config/test.exs` to `TicketLookup`. Inspect the synthetic prompts and
manifest from the [export script](agent-evidence/export_pilot.exs).
Run the [host test](agent-evidence/host_pilot.exs) from the copy.

```sh
cp "$tune/docs/progress/agent-evidence/host_pilot.exs" test/tune_probe_test.exs
TUNE_EBIN="$tune/_build/test/lib/tune/ebin" MIX_ENV=test mix test test/tune_probe_test.exs --seed 42
```

Inspect `requests.jsonl`, the three revision reports and `paired.json`
in the scratch directory. Expect 90 requests per measured revision plus
one after restore. The local run used cached Jidoka dependencies. No
changes to the Jidoka checkout were necessary.

## Remaining decisions

B requires a merged candidate and separate release approval. Check the
published consumer through the [release workflow](../releasing.md).
D2 requires approved data, a model and explicit spend and latency limits.
Keep new cases sealed for that measurement. No live model or production
change formed part of this rehearsal.
