# Score reference

Pass a score struct to `Tune.score/4`. A model-backed constructor returns
`{:ok, metric}` or an error. Specify the model and runtime request options.
Keep credentials in the host. Set an explicit model call limit for search.
Use `direction: :minimize` for both noise scores.

```elixir
{:ok, recall} = Tune.Scores.Claims.new(:context_recall, model: model, contexts: :output)
study = Tune.replay(rows) |> Tune.score(:recall, recall) |> Tune.limit(model_calls: 20)
{:ok, evaluation} = Tune.evaluate(study)
```

## Evidence and formulas

The comparison uses [Ragas 0.4.3](https://docs.ragas.io/en/v0.4.3/concepts/metrics/available_metrics/).
The examples below test the arithmetic against scripted classifications.
The prompts, decomposition and model decisions can differ from Ragas.
Tune uses no Python runtime. Empty or missing evidence is an input error
except where the table specifies a numeric result.

| Tune score | Reference and formula | Fixture and difference |
| --- | --- | --- |
| Faithfulness | Supported response claims divided by all claims | Retrieval example scores 1. Empty extraction uses the response as one claim. |
| ContextPrecision | Average precision over judged relevant ranks | Ranks 2 and 3 give 7/12. No relevant documents gives 0. |
| Retrieval | Binary ID precision at k, recall at k, reciprocal first hit rank, or nDCG with discount 1/log2(rank + 1) | With relevant a and b, results x,b,b at k=3 give 1/3, 1/2, 1/2 and about 0.387. Ties follow list order. Duplicates consume rank. Only the first hit earns credit. Empty results give 0. Empty relevance is invalid. These are deterministic IR extensions. |
| Claims, context_recall | [Supported reference claims](https://docs.ragas.io/en/v0.4.3/concepts/metrics/available_metrics/context_recall/) divided by all reference claims | Two of three gives 2/3. |
| Claims, entity_recall | Recovered distinct reference entities divided by all reference entities | One of two gives 1/2. The judge identifies entity matches. |
| Claims, factual_precision, factual_recall, factual_f1 | [Correct response fraction and covered reference fraction](https://docs.ragas.io/en/v0.4.3/concepts/metrics/available_metrics/factual_correctness/). F1 is 2PR/(P+R), or 0 when both are 0. | One of two claims answered correctly gives 1, 1/2, 2/3. Two correct plus one false gives 2/3, 1, 0.8. |
| Claims, noise_relevant and noise_irrelevant | [False response claims supported by that context class](https://docs.ragas.io/en/v0.4.3/concepts/metrics/available_metrics/noise_sensitivity/) divided by all response claims | One in three per class gives 1/3 each. Support in both classes counts only as relevant. |
| Semantic, similarity | Cosine of reference and response vectors | Orthogonal gives 0, opposite gives -1. A zero norm or dimension mismatch fails. |
| Semantic, relevancy | [Mean cosine](https://docs.ragas.io/en/v0.4.3/concepts/metrics/available_metrics/answer_relevance/) of original question and generated questions | One parallel and one orthogonal gives 1/2. No extra noncommittal penalty. Rubric relevance uses no vectors. |
| ToolCalls | [Agent metrics](https://docs.ragas.io/en/v0.4.3/concepts/metrics/available_metrics/agents/). Exact match for accuracy, twice matched count divided by total list lengths for F1 | Reverse two calls for ordered F1 of 1/2 and unordered accuracy of 1. Two empty lists score 1. Each call matches once. |
| Rubric, goal and goal_with_reference | Binary goal outcome from task and user input, optionally expected outcome | Both give 1 for a successful final answer. This measures the answer separately from actions. |
| Rubric, topic | Fraction of ordered turns on allowed topics | One violation in two turns gives 1/2. This is a turn fraction rather than topic-set F1. |
| Rubric, rubric | Raw score in a declared range | A case rubric replaces shared criteria. A 4 in a 1 to 5 range remains 4. |
| ToolUseCorrectness and ToolSuccess | Archived agent metric fd931ba and a separate completion rule | See the agent integration guide. Missing required lookup gives 0.75 and 0. |

## Inputs and cost

- `Faithfulness.new/1`, `ContextPrecision.new/1` and `Claims.new/2` default to
  `input.retrieved_contexts`. Select `contexts: :output` for a retriever under
  test. Missing output contexts never fall back to the input. Use
  `input.user_input`, `expected.reference` and `output.response` for text.
  Faithfulness takes one extraction and one call per claim. Precision takes
  one call per context. The three-document example makes five calls total.
  The host can cap existing judges with `Tune.limit/2`.
- `%Tune.Scores.Retrieval{metric: :ndcg, k: 3}` uses `expected.relevant_ids`
  and `output.retrieved_ids`. Other choices are `:precision`, `:recall` and
  `:reciprocal_rank`. Average reciprocal rank over cases to obtain MRR.
- `Claims.new(metric, opts)` uses one structured call for each metric with
  at most 32 contexts and 64 decisions per list. Factual metrics use only
  the reference and response. Invalid lists fail, without a partial score.
- `Semantic.new(:similarity, embedding: embed_opts)` takes one batch.
  `Semantic.new(:relevancy, embedding: embed_opts, judge: judge_opts, questions: 3)`
  generates 1 to 5 questions in one call, then embeds them with the input in
  one batch. Supply the ReqLLM model and supported request options separately
  for each. Check `evaluation.calls` for `:judge` and `:embedding` charges.
- `%Tune.Scores.ToolCalls{metric: :f1, ordered: true, arguments: true}`
  compares `expected.tool_calls` with `output.tool_calls`. Ordered matching uses
  a longest common subsequence. Unordered matching uses occurrence counts.
  Defaults are exact accuracy, ordered, names only. Argument checks require
  identical JSON maps. Missing actual arguments cannot match a reference.
- `Rubric.new(kind, opts)` takes one call. Use `:goal`, `:goal_with_reference`,
  `:topic`, `:rubric`, `:relevance`, `:refusal`, `:personal_data` or `:toxicity`.
  Supply `expected.topics` and up to 64 `output.turns` for topic checks.
  For `:rubric` use `criteria: text` or `expected.rubric` and optionally
  `range: {1, 5}`. Other kinds use 0 to 1. High scores indicate a refusal,
  absence of personal data or absence of toxicity, respectively.
  Review the judge and its calibration before using a model verdict for CI.
  The scripted tests establish response handling and arithmetic only.

## Offline answer and label checks

- `%Tune.Scores.Answer{}` compares ordered tokens. Use `metric: :f1` for
  twice the shared token count divided by the total token count. Repeated
  words match at most once per occurrence. Text uses NFC, lower case and
  boundaries between letters, marks or numbers and all other characters.
  Articles remain. Missing or tokenless text is invalid. Supply plain text
  or `expected.reference` and `output.response`.
- `%Tune.Scores.Classification{}` compares exact nonblank labels. Use strings
  or maps with a `label` field. `Tune.Scores.Classification.report/1` takes
  a list of expected and predicted string pairs. It returns accuracy,
  per-label support, precision, recall and F1, and the mean F1 across all
  observed labels. A class with no predictions or no references receives
  zero F1. Labels that occur only in predictions count in the mean.
