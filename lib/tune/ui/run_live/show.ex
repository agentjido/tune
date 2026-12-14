if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.RunLive.Show do
    @moduledoc false
    use Tune.UI.Web, :live_view
    alias Tune.UI.RunLive.Rows

    @impl true
    def mount(%{"id" => id}, _session, socket) do
      case Tune.UI.Store.get_run(id) do
        nil ->
          {:ok, push_navigate(socket, to: "/")}

        run ->
          if connected?(socket) and run.status in [:queued, :running],
            do: Process.send_after(self(), :refresh, 250)

          {:ok, assign_run(socket, run)}
      end
    end

    @impl true
    def handle_info(:refresh, socket) do
      run = Tune.UI.Store.get_run(socket.assigns.run.id)
      if run.status in [:queued, :running], do: Process.send_after(self(), :refresh, 250)
      {:noreply, assign_run(socket, run)}
    end

    @impl true
    def handle_event("cancel", _params, socket) do
      :ok = Tune.UI.Runner.cancel(socket.assigns.run.id)
      {:noreply, assign_run(socket, Tune.UI.Store.get_run(socket.assigns.run.id))}
    end

    def handle_event("filter-rows", params, socket) do
      {:noreply,
       assign(socket,
         row_page: 0,
         row_query: params["query"] || "",
         row_outcome: params["outcome"] || "",
         expanded: nil
       )}
    end

    def handle_event("row-page", %{"direction" => direction}, socket) do
      page = socket.assigns.row_page + if(direction == "next", do: 1, else: -1)
      {:noreply, assign(socket, row_page: max(page, 0), expanded: nil)}
    end

    def handle_event("row-detail", %{"row" => index}, socket) do
      case Integer.parse(index) do
        {n, ""} -> {:noreply, assign(socket, expanded: if(socket.assigns.expanded != n, do: n))}
        _ -> {:noreply, socket}
      end
    end

    def handle_event("compare", %{"split" => split}, socket) do
      run = socket.assigns.run
      study = Tune.UI.Store.get_study(run.study_id)

      case Tune.UI.Runner.start(study, :compare, split: split, from: run.id) do
        {:ok, comparison} -> {:noreply, push_navigate(socket, to: "/runs/#{comparison.id}")}
        {:error, error} -> {:noreply, assign(socket, comparison_error: error)}
      end
    end

    @impl true
    def render(assigns) do
      ~H"""
      <.shell title={@heading} active="runs" subtitle={@run.id}>
        <:action>
          <.action :if={@run.mode == :compare && @run.result} href={"/runs/#{@run.id}/compare"}>Inspect cases →</.action>
          <.action :if={@run.mode != :compare || !@run.result} href={"/studies/#{@run.study_id}/run"}>Run setup</.action>
        </:action>
        <div class="mb-5 flex flex-wrap items-center gap-4 border-b border-gray-700 pb-5 text-sm">
          <a class="text-emerald-300 hover:underline" href={"/studies/#{@run.study_id}"}>Study overview</a>
          <span role="status" class="font-mono">{@run.status}</span>
          <span :if={@view && @view.score}>Selected score · <strong class="text-emerald-300">{format_number(@view.score)}</strong></span>
          <span :if={@duration} class="text-gray-400">{@duration}s</span>
          <div role="status" class="flex flex-wrap gap-3 text-gray-300">
            <span>Rows · {@run.progress.rows}</span>
            <span :if={@run.mode in [:tune, :verify]}>Candidates · {@run.progress.candidates}</span>
            <span :if={@run.progress.generations > 0}>Generations · {@run.progress.generations}</span>
          </div>
          <button :if={@run.status in [:queued, :running]} class="btn btn-sm btn-outline"
            disabled={@run.cancel_requested?} phx-click="cancel" phx-disable-with="Cancelling…">{if @run.cancel_requested?, do: "Cancelling…", else: "Cancel"}</button>
        </div>
        <div :if={@run.error} class="alert alert-error mb-6">{error_message(@run.error)}</div>
        <div :if={@comparison_error} class="alert alert-error mb-6">{error_message(@comparison_error)}</div>
        <.decision :if={@run.mode == :verify && is_map(@run.result) && Map.has_key?(@run.result, :selected)} run={@run} report={@run.result} />
        <section :if={@run.artifact} class="mb-6 flex flex-wrap items-center justify-between gap-3 rounded-lg border border-gray-700 p-5">
          <div>
            <h2 class="text-lg font-semibold">{if @run.mode == :verify, do: "Verified artifact", else: "Candidate artifact"}</h2>
            <.learned_values artifact={@run.artifact} id="learned-values"/>
            <p class="mt-2 text-sm text-gray-400">{if @run.mode == :verify, do: "Review the test results before you use this artifact.", else: "Search output only. Run verification before adoption."}</p>
          </div>
          <div class="flex flex-wrap items-center gap-3">
            <a :if={@run.mode == :tune} href={"/studies/#{@run.study_id}/verify"} class="btn btn-sm">Verify a search</a>
            <a class="btn btn-sm bg-emerald-300 text-gray-950 hover:bg-emerald-200" href={"/runs/#{@run.id}/artifact"}>Download JSON</a>
          </div>
        </section>
        <.compare_form :if={@comparison} comparison={@comparison} />
        <div :if={@run.mode == :evaluate && @run.result} class="mb-5 flex flex-wrap items-center gap-4">
          <span :if={@revision} class="font-semibold">{@revision}</span>
          <a href={"/runs?candidate=#{@run.id}"} class="text-sm text-emerald-300 hover:underline">Compare saved evaluations →</a>
        </div>
        <p :if={@source_stop} class="alert alert-warning">Partial search · {@source_stop}. This comparison uses the best available result.</p>
        <.comparison_report :if={@run.mode == :compare && @run.result} report={@run.result} />
        <.history :if={match?(%Tune.Result{history: [_ | _]}, @run.result)} result={@run.result} />
        <section :if={@view} class="card mb-6 border rounded-lg border-gray-700 bg-white/[0.02]">
          <div class="card-body gap-6">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <h2 class="card-title">{if @run.mode == :verify, do: "Test results", else: "Result"}</h2>
              <div class="flex flex-wrap gap-2">
                <span class="badge badge-ghost">{@view.calls} calls</span>
                <span class="badge badge-ghost">{@view.tokens} tokens</span>
                <span class="badge badge-ghost">{@view.stop_reason}</span>
              </div>
            </div>
            <div :if={@view.metrics != []} class="overflow-x-auto">
              <table class="table table-sm">
                <thead><tr><th>Metric</th><th>Mean</th><th>Coverage</th></tr></thead>
                <tbody>
                  <tr :for={metric <- @view.metrics}>
                    <td>{metric.name}</td><td>{format_number(metric.mean)}</td><td>{format_number(metric.coverage)}</td>
                  </tr>
                </tbody>
              </table>
            </div>
            <p :if={@view.improvement}>Selected score change: {format_number(@view.improvement)}</p>
            <Rows.results :if={@view.rows != []} rows={@view.rows} recipe={@recipe}
              page={@row_page} query={@row_query} outcome={@row_outcome} expanded={@expanded} />
            <div class="grid gap-4 md:grid-cols-2">
              <div class="rounded-box border border-gray-700 p-4">
                <h3 class="font-semibold">Score</h3>
                <.chart
                  id={"#{@run.id}-score-chart"}
                  labels={@view.score_labels}
                  values={@view.score_values}
                />
              </div>
              <div class="rounded-box border border-gray-700 p-4">
                <h3 class="font-semibold">Rows</h3>
                <.chart
                  id={"#{@run.id}-rows-chart"}
                  labels={@view.status_labels}
                  values={@view.status_values}
                />
              </div>
            </div>
          </div>
        </section>
        <.run_evidence :if={@run.evidence} run={@run} />
      </.shell>
      """
    end

    defp decision(assigns) do
      ~H"""
      <section class="mb-6 space-y-4 rounded-lg border border-gray-700 bg-white/[0.02] p-5">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h2 class="text-xl font-bold">{if @report.selected == :candidate, do: "Candidate selected", else: "Keep baseline"}</h2>
          <a class="text-sm text-emerald-300 hover:underline" href={"/runs/#{@run.id}/compare"}>Inspect validation →</a>
        </div>
        <dl class="grid gap-4 sm:grid-cols-3">
          <div :for={{name, score} <- [{"Baseline validation", @report.validation.baseline.selected_score}, {"Candidate validation", @report.validation.challenger.selected_score}, {"Selected test score", @report.test.selected_score}]}>
            <dt class="text-sm text-gray-400">{name}</dt>
            <dd class="font-mono text-2xl">{format_number(score)}</dd>
          </div>
        </dl>
        <p class="text-sm text-gray-300">Validation decides which target to test. Only the {@report.selected} ran on the test split. No changes have been deployed.</p>
      </section>
      <.history :if={@report.search.history != []} result={@report.search} />
      """
    end

    defp run_evidence(assigns) do
      assigns = assign(assigns, :evidence, assigns.run.evidence)

      ~H"""
      <section class="card mb-6 border rounded-lg border-gray-700 bg-white/[0.02]">
        <div class="card-body gap-3">
          <h2 class="card-title">Run evidence</h2>
          <p>{@evidence.study_name} · {@evidence.recipe}</p>
          <p>Splits: {Enum.join(@evidence.splits, ", ")}</p>
          <p :if={@run.source_run_id}>
            Search run <a class="link" href={"/runs/#{@run.source_run_id}"}>{@run.source_run_id}</a>
          </p>
          <dl>
            <div :for={{split, dataset} <- Enum.sort(@evidence.datasets)} class="mb-2">
              <dt class="font-medium">{split}</dt>
              <dd :for={{stage, label} <- [source: "Source rows", effective: "Effective cases"]} :if={dataset[stage]}>
                <span>{label} · {dataset[stage].rows}</span>
                <code class="block break-all text-xs">{dataset[stage].fingerprint}</code>
              </dd>
            </div>
          </dl>
          <h3 class="font-semibold">Declared scores</h3>
          <ul>
            <li :for={score <- @evidence.scores}>
              {score.name} · {score.direction} · {score.argument} · {score.metric}
              <span :if={score.range}> · range {inspect(score.range)}</span>
              <span :if={!is_nil(score.failure_score)}> · failure score {score.failure_score}</span>
            </li>
          </ul>
          <p :if={@evidence.selector}>Selection: {inspect(@evidence.selector)}</p>
          <div :if={map_size(@evidence.models) > 0}>
            <h3 class="font-semibold">Declared models</h3>
            <dl>
              <div :for={{role, config} <- Enum.sort(@evidence.models)}>
                <dt>{role} · {config["model"]}</dt>
                <dd class="text-sm">{inspect(Map.delete(config, "model"))}</dd>
              </div>
            </dl>
          </div>
          <div :if={@run.result && @run.mode != :compare}>
            <.successful_models result={@run.result} />
          </div>
        </div>
      </section>
      """
    end

    defp comparison_report(assigns) do
      ~H"""
      <section class="card border rounded-lg border-gray-700 bg-white/[0.02]">
        <div class="card-body gap-4">
          <h2 class="card-title">Paired comparison · {@report.split}</h2>
          <div :if={!@report.complete?} class="alert alert-warning">Incomplete comparison</div>
          <div class="grid gap-2 md:grid-cols-2">
            <div :for={{label, evaluation} <- [{"Baseline", @report.baseline}, {"Winner", @report.challenger}]}
                 class="rounded-box border border-gray-700 p-3">
              <h3 class="font-semibold">{label}</h3>
              <p>{call_count(evaluation.calls)} calls · {evaluation.usage.total} tokens · {evaluation.stop_reason}</p>
              <p :if={evaluation.metadata[:reported_cost]}>Recorded cost: ${evaluation.metadata.reported_cost}</p>
              <.successful_models result={evaluation} />
            </div>
          </div>
          <div class="overflow-x-auto">
            <table class="table table-sm">
              <thead>
                <tr><th>Metric</th><th>Direction</th><th>Baseline mean</th><th>Winner mean</th><th>Change</th><th>Pairs</th><th>Improved</th><th>Regressed</th><th>Tied</th><th>Errors</th><th>Unpaired</th></tr>
              </thead>
              <tbody>
                <tr :for={{name, metric} <- Enum.sort(@report.metrics)}>
                  <td>{name}</td><td>{metric.direction}</td>
                  <td>{format_number(metric.baseline_mean)}</td><td>{format_number(metric.challenger_mean)}</td>
                  <td>{format_number(metric.delta)}</td>
                  <td>{metric.paired_count}/{length(@report.case_ids)}</td>
                  <td :for={status <- [:improved, :regressed, :tied, :error, :unpaired]}>{Map.get(metric.counts, status, 0)}</td>
                </tr>
              </tbody>
            </table>
          </div>
          <div class="overflow-x-auto">
            <table class="table table-sm">
              <thead><tr><th>Row</th><th>Metric</th><th>Baseline</th><th>Winner</th><th>Outcome</th><th>Evidence</th></tr></thead>
              <tbody>
                <tr :for={{id, name, change} <- comparison_rows(@report)}>
                  <td>{id}</td><td>{name}</td>
                  <td>{format_number(change.baseline)}</td><td>{format_number(change.challenger)}</td>
                  <td><span class={["badge", row_badge_class(change.status)]}>{change.status}</span></td>
                  <td>
                    <details>
                      <summary>Outputs</summary>
                      <.row_output label="Baseline" observation={@report.rows[id].baseline} metric={name} />
                      <.row_output label="Winner" observation={@report.rows[id].challenger} metric={name} />
                    </details>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>
      </section>
      """
    end

    defp history(assigns) do
      ~H"""
      <details class="mb-4 overflow-x-auto rounded-box border border-gray-700 p-4">
        <summary class="cursor-pointer font-semibold">Candidate history ({length(@result.history)})</summary>
        <p :if={length(@result.history) > 50} class="mt-2 text-sm">Showing the last 50 candidates.</p>
        <table class="table table-sm mt-2">
          <thead><tr><th>Candidate</th><th>Learned values</th><th>Selected score</th><th>Validation</th></tr></thead>
          <tbody>
            <tr :for={candidate <- Enum.take(@result.history, -50)}>
              <td>
                {candidate.id}
                <span :if={@result.best && candidate.id == @result.best.id} class="badge badge-success">Best</span>
              </td>
              <td><code class="whitespace-pre-wrap break-all text-xs">{inspect(candidate.parameters, limit: 6, printable_limit: 200)}</code></td>
              <td>{if candidate.evaluation, do: format_number(candidate.evaluation.selected_score), else: "—"}</td>
              <td>{validation_status(candidate.evaluation)}</td>
            </tr>
          </tbody>
        </table>
      </details>
      """
    end

    defp validation_status(nil), do: "Unscored"
    defp validation_status(%{eligible?: true, complete?: true}), do: "Eligible"
    defp validation_status(_), do: "Ineligible"

    defp comparison_rows(report) do
      for id <- report.case_ids,
          {name, change} <- Enum.sort(report.rows[id].metrics),
          do: {id, name, change}
    end

    defp row_output(assigns) do
      assigns = assign(assigns, :error, row_error(assigns.observation, assigns.metric))

      ~H"""
      <p class="font-medium">{@label}</p>
      <p :if={!@observation}>No observation</p>
      <div :if={@observation}>
        <p :if={@error} class="text-error">{error_message(@error)}</p>
        <code class="text-xs">{inspect(@observation.output, limit: 8, printable_limit: 250)}</code>
      </div>
      """
    end

    defp row_error(nil, _metric), do: nil

    defp row_error(%{score_errors: errors, error: error}, _metric) when map_size(errors) == 0,
      do: error

    defp row_error(%{score_errors: errors}, metric), do: errors[metric]

    defp successful_models(assigns) do
      assigns = assign(assigns, :models, Tune.UI.Evidence.successful_models(assigns.result))

      ~H"""
      <h4 class="font-medium">Models that returned responses</h4>
      <p :if={@models == []}>None recorded</p>
      <ul><li :for={model <- @models}>{model.role} · {model.model}</li></ul>
      """
    end

    defp assign_run(socket, run) do
      summary = Tune.UI.Run.summary(run)

      mode =
        %{evaluate: "Evaluation", tune: "Search", compare: "Comparison", verify: "Verification"}[
          run.mode
        ]

      assign(socket,
        heading: "#{summary.name} · #{mode}",
        revision: summary.revision,
        recipe: run.evidence && run.evidence.recipe,
        row_query: "",
        row_outcome: "",
        row_page: 0,
        expanded: nil,
        run: run,
        view: result_view(run.result),
        duration: duration(run),
        comparison: report_comparison(run),
        source_stop:
          run.source_run_id &&
            Tune.UI.Run.partial_reason(Tune.UI.Store.get_run(run.source_run_id)),
        comparison_error: nil
      )
    end

    defp report_comparison(%{mode: :tune, status: status, result: %Tune.Result{}} = run)
         when status in [:completed, :partial] do
      comparison_setup(run, Tune.UI.Store.get_study(run.study_id))
    end

    defp report_comparison(_run), do: nil

    defp result_view(nil), do: nil
    defp result_view(%{test: %Tune.Evaluation{} = test}), do: result_view(test)

    defp result_view(%Tune.Evaluation{} = evaluation) do
      {labels, values} = score_series([{"Selected", evaluation.selected_score}])
      evaluation_view(evaluation, labels, values, nil)
    end

    defp result_view(%Tune.Comparison{}), do: nil

    defp result_view(%Tune.Result{} = result) do
      best = result.best && result.best.evaluation
      evaluation = best || result.baseline
      baseline_score = result.baseline && result.baseline.selected_score
      best_score = best && best.selected_score

      {labels, values} =
        [{"Baseline", baseline_score}, {"Best", best_score}]
        |> Enum.filter(fn {_label, value} -> is_number(value) end)
        |> Enum.unzip()

      improvement =
        if is_number(baseline_score) and is_number(best_score),
          do: best_score - baseline_score

      if evaluation do
        evaluation_view(evaluation, labels, values, improvement,
          calls: result.calls,
          usage: result.usage,
          stop_reason: result.stop_reason
        )
      end
    end

    defp score_series(entries) do
      entries |> Enum.filter(fn {_label, value} -> is_number(value) end) |> Enum.unzip()
    end

    defp evaluation_view(evaluation, labels, values, improvement, overrides \\ []) do
      statuses = Enum.frequencies_by(evaluation.observations, & &1.status)
      {status_labels, status_values} = Enum.unzip(statuses)

      %{
        score: evaluation.selected_score,
        metrics: Enum.sort_by(Map.values(evaluation.summaries), & &1.name),
        score_labels: labels,
        score_values: values,
        improvement: improvement,
        status_labels: Enum.map(status_labels, &execution_label/1),
        status_values: status_values,
        calls: call_count(Keyword.get(overrides, :calls, evaluation.calls)),
        tokens: Keyword.get(overrides, :usage, evaluation.usage)[:total] || 0,
        stop_reason: Keyword.get(overrides, :stop_reason, evaluation.stop_reason),
        rows: evaluation.observations
      }
    end

    defp execution_label(:ok), do: "Completed"
    defp execution_label(status), do: status |> to_string() |> String.capitalize()

    defp call_count(calls) do
      calls
      |> Map.values()
      |> Enum.filter(&is_number/1)
      |> Enum.sum()
    end

    defp duration(%{started_at: nil}), do: nil

    defp duration(run) do
      finished_at = run.finished_at || DateTime.utc_now()

      (DateTime.diff(finished_at, run.started_at, :microsecond) / 1_000_000)
      |> Float.round(2)
    end

    defp format_number(nil), do: "—"
    defp format_number(value) when is_float(value), do: Float.round(value, 4)
    defp format_number(value), do: value

    defp row_badge_class(status) when status in [:ok, :improved], do: "badge-success"
    defp row_badge_class(status) when status in [:error, :regressed], do: "badge-error"
    defp row_badge_class(:tied), do: "badge-ghost"
    defp row_badge_class(_status), do: "badge-warning"
  end
end
