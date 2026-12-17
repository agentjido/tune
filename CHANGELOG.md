# Changelog

<!-- changelog -->

## [v0.6.0](https://github.com/agentjido/tune/compare/v0.5.1...v0.6.0) (2026-12-17)




### Features:

* ui: build the Tune evaluation workbench (#13) by mikehostetler

* artifacts: export only the verified selection by mikehostetler

* inspect search history and reproduce offline comparisons by mikehostetler

* import verified ATIF tool evidence and score answer and label quality by mikehostetler

* resume reflective searches from completed iterations by mikehostetler

* optimize one host instruction using selected score feedback by mikehostetler

* verify searches on disjoint validation and test data by mikehostetler

* suites: preserve source IDs and block incomplete host evidence by mikehostetler

* suites: evaluate repeated trials and compare saved reports by case by mikehostetler

* suites: validate named datasets and add deterministic output checks by mikehostetler

* scores: add tool matching, goal, topic and rubric evaluation by mikehostetler

* scores: measure cosine similarity and response relevancy with explicit embedding costs by mikehostetler

* scores: evaluate ranked retrieval, claim support and noise by mikehostetler

* scores: validate agent traces and score task and tool outcomes by mikehostetler

### Bug Fixes:

* gepa: finish callback evaluations after the final proposal call by mikehostetler

* require current agent evidence and preserve search stop conditions by mikehostetler

* ci: load replay fixtures from the checkout during package tests by mikehostetler

* scores: load score modules before checking callback exports by mikehostetler

* ui: show partial runs and keep their winners available for comparison by mikehostetler

* artifacts: validate call roles and UTF-8 and retain score provenance by mikehostetler

* runtime: preserve union types, nested validation and scoped KNN demos by mikehostetler

* artifacts: preserve recursive field types and guard legacy loads by mikehostetler

* search: stop empty runs and report partial populations accurately by mikehostetler

* optimizers: exclude invalid scores, honor demo limits and clean up cancellation by mikehostetler

* evaluation: retain judge charges and reject interrupted candidates by mikehostetler

### Documentation:

* plan verified exports and an offline Jidoka pilot by mikehostetler

* record verification results for search and agent evaluation by mikehostetler

* plan deeper verification and search in Tune by mikehostetler

* publish local verification evidence and the host integration guide by mikehostetler

* record Tune hardening and evaluation plan by mikehostetler

## [0.5.1](https://github.com/agentjido/tune/compare/v0.5.0...v0.5.1) (2026-11-19)




### Bug Fixes:

* optimizer: record effective merge settings in Anything artifacts by mikehostetler

* runtime: count tokens from all recorded replies by mikehostetler

* deps: remove Tune's direct Req dependency by mikehostetler

### Documentation:

* readme: explain Tune use cases and capabilities by mikehostetler

* guides: add 19 Livebooks and update seven Markdown guides by mikehostetler

## 0.5.0

First public beta of Tune.

- Evaluate Elixir functions, structured prompts, and saved answers with named scores.
- Search Elixir parameters and prompt examples. Compare the winner with its baseline on a held-out dataset.
- Use Chat, JSON, or XML adapters with ReqLLM. Preview rendered messages before inference.
- Export learned values as versioned JSON artifacts and apply them in the host app.
- Try the experimental local workbench for study setup, run reports, and artifact downloads.
