# Tune verification and search roadmap

**TUNE-12** covers one pull request after eb54492. Mike owns acceptance at PR review.
Codex owns implementation and offline checks. Review each phase against the evidence
below. Record observations in [progress](../progress/2026-12-13-tune-verification-and-search.md).

## Goal and limits

Make the result of an ordinary Tune pipeline easier to trust, reproduce and explain.
[Imp experiments](https://imp.hexdocs.pm/Imp.Experiment.html) and
[Imp benchmarks](https://github.com/deepfates/imp/blob/main/research/BENCHMARKS.md)
illustrate useful outcomes. Implement them independently in Tune.
Keep ordinary functions, immutable values, Zoi contracts and the existing ReqLLM boundary.
No dependency on Imp, Jido or Jidoka. No agent runtime, execution graph, storage service,
training backend, provider traffic, publication or automatic promotion.

## Decisions and checks

The following implementation choices follow the request for a simple Tune API.
The listed prerequisite must pass its checks before integration. Mike can revisit
each choice if any check fails or the indicated limits exclude a real host.

| ID | Needs | Question and choice | Acceptance evidence |
| --- | --- | --- | --- |
| V1 | — | How can a caller prove separation? Add one terminal to snapshot finite splits once, reject reused inputs and explicit IDs, select on validation and report test evidence. Guard direct comparison of live winners too. | Reproduce the old grid false positive. Reject it before execution in strict mode. Prove ties, minimization, invalid scores, partial runs and cancellation behave correctly. |
| V2 | V1 | How can the host improve an agent? Reuse reflective search to change one named instruction on a callback target. Keep tool execution and feedback disclosure in host code. | With fixed replies show a missed lookup becomes a verified success. Check budget, score, artifact reload and withheld evidence. |
| V3 | V2 | How can long searches resume? Supply a checkpoint at a completed reflective iteration with the search state and budget. Keep ownership with the caller. | Compare a resumed seeded run with an uninterrupted one. Refuse changed inputs or settings. Keep runtime state out of deployment artifacts. |
| V4 | — | How do other tools supply evidence? Convert a bounded ATIF trace into the same allowlisted agent row. Add normalized answer and classification scores. | Check failures, missing results, duplicates, retry order, private fields, token counts and class imbalance. |
| V5 | V1, V2, V3, V4 | How does a developer inspect and repeat the work? Shorten predictor setup, compare learned fields, show search history, and publish a runnable offline lesson and benchmark. | Reproduce paired scores and operation counts on fixed inputs. Check the notebook, workbench and documentation. |

## Implementation and recovery

Start V1 and V4 independently. [Compiler](../../lib/tune/pipeline/compiler.ex)
currently reads one comparison split and [program search](../../lib/tune/search/program.ex)
checks train against validation only. Use the existing case normalization and limits.
Keep lazy single-split operations available for streams. A strict run needs finite data.
Use [reflective search](../../lib/tune/optimizers/reflective.ex) for V2 and V3.
Keep checkpoints separate from [artifacts](../../lib/tune/artifact.ex).
Keep the original host configuration for rollback. Discard a checkpoint after a contract change.
Never replay an uncertain side effect to recover a search.

Review the branch with unit coverage of at least 90%, full offline tests, examples,
quality checks, docs and CI. Host effectiveness on real data remains unmeasured.
The PR is the review point for release scope and future live experiments.
