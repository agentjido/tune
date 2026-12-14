if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.RunLive.Compare do
    @moduledoc false
    use Tune.UI.Web, :live_view

    alias Tune.UI.Inspection
    alias Tune.UI.Run
    alias Tune.UI.RunLive.Pane
    alias Tune.UI.Runner
    alias Tune.UI.Store

    @tabs [{"trace", "Trace"}, {"checks", "Checks"}, {"raw", "Raw data"}]
    @filters ~w(improved regressed failed changed tied error unpaired)

    @impl true
    def mount(%{"id" => id} = params, _session, socket) do
      socket =
        assign(socket,
          id: id,
          baseline: params["baseline"],
          requested: params["case"],
          requested_trial: params["trial"],
          query: "",
          filter: "",
          tab:
            if(params["view"] in ["matrix", "raw", "checks"], do: params["view"], else: "trace"),
          tabs: @tabs,
          filters: @filters,
          error: nil,
          report: nil,
          loading: true
        )

      {:ok, load(socket)}
    end

    @impl true
    def handle_info(:refresh, socket), do: {:noreply, load(socket)}

    defp load(socket) do
      run = Store.get_run(socket.assigns.id)
      base = socket.assigns.baseline && Store.get_run(socket.assigns.baseline)

      cond do
        is_nil(run) or (socket.assigns.baseline != nil and is_nil(base)) ->
          push_navigate(socket, to: "/runs")

        pending?(run) or pending?(base) ->
          if connected?(socket), do: Process.send_after(self(), :refresh, 200)
          socket

        true ->
          case report(run, base) do
            {:ok, report} -> ready(socket, report, run, base)
            {:error, reason} -> assign(socket, loading: false, error: reason)
          end
      end
    end

    defp pending?(%{status: state}), do: state in [:queued, :running]
    defp pending?(_), do: false

    defp report(%{result: %Tune.Comparison{} = report}, nil), do: {:ok, report}
    defp report(%{mode: :verify, result: %{validation: report}}, nil), do: {:ok, report}
    defp report(run, base), do: Inspection.pair(base, run)

    defp ready(socket, report, run, base) do
      recipe = run.evidence.recipe
      cases = Inspection.cases(report)
      name = run.evidence.study_name
      choices = if base, do: alternatives(run, base), else: []

      left = side(base, report.baseline, "Baseline", recipe)
      right = side(run, report.challenger, "Candidate", recipe)
      {left, right} = distinct_labels(left, right, base, run)

      socket
      |> assign(
        run: run,
        base: base,
        recipe: recipe,
        study_name: name,
        loading: false,
        report: report,
        cases: cases,
        choices: choices,
        left: left,
        right: right
      )
      |> filter("", "", socket.assigns.requested)
      |> choose_trial(socket.assigns.requested_trial)
      |> remember()
    end

    defp distinct_labels(%{label: same} = left, %{label: same} = right, %{} = base, run),
      do: {%{left | label: "#{same} · #{base.id}"}, %{right | label: "#{same} · #{run.id}"}}

    defp distinct_labels(left, right, _, _), do: {left, right}

    defp alternatives(run, base) do
      Store.list_runs()
      |> Enum.filter(fn other ->
        other.study_id == run.study_id and Inspection.comparable?(base, other)
      end)
      |> Enum.map(&{&1.id, title(&1, &1.id)})
    end

    defp side(run, evaluation, default, recipe) do
      %{label: title(run, default), summary: Inspection.summary(evaluation, recipe)}
    end

    defp title(%{mode: :evaluate, study_snapshot: %{config: config}, id: id}, _) do
      Run.revision(config) || id
    end

    defp title(_, default), do: default

    @impl true
    def handle_params(_params, _url, socket), do: {:noreply, socket}

    @impl true
    def handle_event("filter", params, socket) do
      location(filter(socket, params["query"] || "", params["status"] || "", nil))
    end

    def handle_event("clear", _, socket), do: location(filter(socket, "", "", nil))

    def handle_event("case", %{"id" => id}, socket) do
      next = select_case(socket, id)
      location(if(next.assigns.tab == "matrix", do: assign(next, tab: "trace"), else: next))
    end

    def handle_event("matrix", _, socket), do: location(assign(socket, tab: "matrix"))

    def handle_event("inspect", %{"id" => id, "trial" => trial}, socket) do
      next = socket |> select_case(id) |> assign(tab: "trace")
      handle_event("trial", %{"trial" => trial}, next)
    end

    def handle_event("move", %{"step" => direction}, socket) do
      delta = if direction == "next", do: 1, else: -1
      idx = socket.assigns.index + delta
      location(select_index(socket, idx))
    end

    def handle_event("tab", %{"tab" => tab}, socket) do
      if List.keymember?(@tabs, tab, 0),
        do: location(assign(socket, tab: tab)),
        else: {:noreply, socket}
    end

    def handle_event("trial", %{"trial" => trial}, socket),
      do: location(choose_trial(socket, trial))

    def handle_event("candidate", %{"candidate" => id}, socket) do
      if List.keymember?(socket.assigns.choices, id, 0) do
        url = path(socket, id)
        {:noreply, push_navigate(socket, to: url)}
      else
        {:noreply, socket}
      end
    end

    def handle_event(
          "rerun",
          _,
          %{assigns: %{recipe: "agent_traces", base: %{}, run: run}} = socket
        ) do
      case Runner.start(run.study_snapshot, :evaluate) do
        {:ok, next} ->
          path = path(socket, next.id)
          {:noreply, push_navigate(socket, to: path)}

        {:error, error} ->
          {:noreply, assign(socket, error: error_message(error))}
      end
    end

    defp choose_trial(%{assigns: %{selected: nil}} = socket, _), do: socket

    defp choose_trial(socket, trial) do
      case Enum.find(socket.assigns.selected.trials, &(to_string(&1.number) == trial)) do
        nil -> socket
        entry -> select_trial(socket, entry)
      end
    end

    defp remember(%{assigns: %{base: %{} = base, run: run, selected: %{}}} = socket) do
      if connected?(socket) do
        Store.remember_comparison(Run.summary(base), Run.summary(run), path(socket, run.id))
      end

      socket
    end

    defp remember(socket), do: socket

    defp location(%{assigns: %{selected: nil}} = socket), do: {:noreply, socket}

    defp location(socket) do
      {:noreply, push_patch(remember(socket), to: path(socket, socket.assigns.id), replace: true)}
    end

    defp path(%{assigns: assigns}, id) do
      query =
        %{
          "baseline" => assigns.base && assigns.base.id,
          "case" => assigns.selected && assigns.selected.id,
          "trial" => if(assigns.selected && assigns.trial.number != 1, do: assigns.trial.number),
          "view" => if(assigns.tab != "trace", do: assigns.tab)
        }
        |> Map.reject(fn {_, value} -> is_nil(value) end)
        |> URI.encode_query()

      "/runs/#{id}/compare?" <> query
    end

    defp filter(socket, query, status, requested) do
      needle = String.downcase(String.trim(query))

      visible =
        for item <- socket.assigns.cases,
            String.contains?(String.downcase("#{item.id} #{item.title}"), needle),
            trial =
              Inspection.matching_trial(
                item,
                status,
                socket.assigns.report,
                socket.assigns.recipe
              ),
            trial != nil,
            do: Map.put(item, :preferred, trial)

      socket
      |> assign(query: query, filter: status, visible: visible)
      |> select_case(requested)
    end

    defp select_case(socket, id) do
      idx = Enum.find_index(socket.assigns.visible, &(&1.id == id)) || 0
      select_index(socket, idx)
    end

    defp select_index(socket, idx) do
      visible = socket.assigns.visible
      index = max(0, min(length(visible) - 1, idx))

      case Enum.at(visible, index) do
        nil -> assign(socket, selected: nil, index: 0)
        item -> socket |> assign(selected: item, index: index) |> select_trial(item.preferred)
      end
    end

    defp select_trial(socket, trial) do
      assign(socket, trial: trial, pair: Map.fetch!(socket.assigns.report.rows, trial.key))
    end

    @impl true
    def render(%{report: nil} = assigns) do
      ~H"""
      <.shell title="Compare" active="runs">
        <p :if={@loading} role="status" class="flex items-center gap-2"><span class="loading loading-spinner loading-sm text-emerald-300"></span>Scoring cases…</p>
        <div :if={@error} role="alert" class="space-y-4">
          <p class="text-rose-300">{@error}</p>
          <a class="link text-emerald-300" href="/runs">Choose runs</a>
          <a class="link ml-4" href={"/runs/#{@id}"}>Run report</a>
        </div>
      </.shell>
      """
    end

    def render(assigns) do
      ~H"""
      <.shell title="Compare" active="runs" compact crumbs={[{"Studies", "/studies"}, {@study_name, "/studies/#{@run.study_id}"}]}>
        <:action>
          <.action :if={@recipe == "agent_traces" && @base} id="run-again" type="button" phx-click="rerun" phx-disable-with="Scoring…" title="Rescore the saved candidate against the same baseline">Run again</.action>
          <.action :if={@recipe != "agent_traces" || !@base} href={"/studies/#{@run.study_id}/run"}>Run setup</.action>
        </:action>
        <div id="inspector" phx-hook="Inspector" class="grid min-h-full min-w-0 sm:h-full sm:grid-cols-[minmax(11.75rem,23%)_minmax(0,1fr)] sm:grid-rows-[minmax(0,1fr)] md:grid-cols-[minmax(14rem,23%)_minmax(0,1fr)]">
          <aside class="flex min-h-0 min-w-0 flex-col border-b border-gray-700 bg-white/[0.015] sm:border-r sm:border-b-0">
            <div class="space-y-3 px-4 pt-4 md:px-5 md:pt-6">
              <div class="flex items-center justify-between">
                <h2 class="text-lg font-bold md:text-xl">Cases</h2>
                <span class="font-mono text-sm text-gray-400" aria-live="polite">{length(@visible)}{if length(@visible) != length(@cases), do: " / #{length(@cases)}"}</span>
              </div>
              <form id="case-filter" phx-change="filter" phx-submit="filter" class="flex items-center gap-2 sm:flex-col sm:items-stretch">
                <label class="input h-10 w-full min-w-0 border-gray-600 bg-transparent px-3 shadow-none focus-within:border-emerald-300">
                  <input id="case-query" type="search" aria-label="Filter cases" aria-keyshortcuts="/" class="min-w-0 font-mono text-sm" placeholder="Filter cases…" name="query" value={@query} phx-debounce="100"/>
                  <kbd class="kbd kbd-sm hidden text-gray-400 lg:inline-flex">/</kbd>
                </label>
                <select class="select select-ghost select-sm w-32 shrink-0 text-gray-300 sm:-ml-2" name="status" aria-label="Filter by outcome">
                  <option value="">All outcomes</option>
                  <option :for={value <- @filters} value={value} selected={@filter == value}>{String.capitalize(value)}</option>
                </select>
              </form>
            </div>
            <div id="cases" class="relative flex mt-2 max-h-28 flex-col sm:mt-0 overflow-y-auto px-2 pb-2 sm:max-h-none sm:flex-1 sm:pt-1 [scrollbar-width:thin] [scrollbar-color:var(--color-gray-700)_transparent]">
              <button :for={entry <- @visible} type="button" title={entry.title} phx-click="case" phx-value-id={entry.id} data-case={entry.id}
                aria-current={if(@selected.id == entry.id, do: "true")}
                class={["flex shrink-0 items-center justify-between gap-1 rounded-r-md border-l-4 px-2 md:gap-3 md:px-3 py-2.5 text-left font-mono text-sm hover:bg-white/5 lg:text-base", if(@selected.id == entry.id, do: "border-emerald-300 bg-emerald-400/15 text-white", else: "border-transparent text-gray-200")]}>
                <span class="truncate">{entry.id}</span>
                <span title={to_string(entry.outcome)} class={color(entry.outcome)}>
                  <span aria-hidden="true">{symbol(entry.outcome)}</span>
                  <span class="sr-only">{entry.outcome}</span>
                </span>
              </button>
            </div>
            <div class="hidden border-t border-gray-700 px-5 py-4 font-mono text-xs text-gray-400 sm:block">
              {length(@cases)} cases · {length(@report.case_ids)} {if @recipe == "agent_traces", do: "trials", else: "pairs"}
            </div>
          </aside>
          <div :if={!@selected} class="p-8">
            <h1 class="mb-4 font-semibold">No matching cases</h1>
            <button id="clear-filter" type="button" class="btn btn-sm" phx-click="clear">Clear filters</button>
          </div>
          <section :if={@selected} class="flex min-h-0 min-w-0 flex-col">
            <div id="case-details" data-selection={"#{@tab}:#{@trial.key}"} class="min-h-0 flex-1 sm:flex sm:flex-col sm:overflow-y-auto">
              <.matrix :if={@tab == "matrix"} cases={@visible} report={@report} left={@left} right={@right} recipe={@recipe} />
              <div :if={@tab != "matrix"} class="shrink-0 px-5 pt-5 md:px-7 md:pt-6">
                <div class="flex flex-wrap items-center justify-between gap-x-3 gap-y-2">
                  <span id="selected-id" class="min-w-0 font-mono text-lg break-all text-emerald-300">{@selected.id}</span>
                  <form :if={length(@selected.trials) > 1} id="trial-form" phx-change="trial">
                    <select class="select select-sm w-auto border-gray-700 bg-transparent text-gray-300" name="trial" aria-label="Trial">
                      <option :for={trial <- @selected.trials} value={trial.number} selected={@trial.number == trial.number}>Trial {trial.number}</option>
                    </select>
                  </form>
                </div>
                <h1 id="case-title" class="mt-2 text-2xl font-bold tracking-tight wrap-anywhere md:text-3xl">{if @recipe == "routing", do: "Ticket risk · "}{@selected.title}</h1>
                <p :if={!@report.complete?} class="mt-2 text-sm text-amber-200" role="alert">Incomplete comparison. Check missing or interrupted trials.</p>
                <p :if={@error} role="alert" class="text-rose-300">{@error}</p>
                <div class="mt-5 flex gap-x-5 sm:gap-x-7" role="group" aria-label="Case view">
                  <button :for={{key, label} <- @tabs} type="button" phx-click="tab" phx-value-tab={key} aria-pressed={to_string(@tab == key)} id={"tab-#{key}"}
                    class={["border-b-[3px] px-1 py-3 text-sm hover:text-white md:text-base", if(@tab == key, do: "border-emerald-300 font-semibold text-white", else: "border-transparent text-gray-300")]}>{label}</button>
                </div>
              </div>
              <div :if={@tab != "matrix"} class="grid min-w-0 grow divide-y divide-gray-700 border-t border-gray-700 sm:grid-cols-2 sm:divide-x sm:divide-y-0">
                <Pane.side id="baseline" side={@left} observation={@pair.baseline} recipe={@recipe} tab={@tab} />
                <Pane.side id="challenger" side={@right} observation={@pair.challenger} recipe={@recipe} tab={@tab} />
              </div>
            </div>
            <div class="flex flex-wrap items-center justify-between gap-2 border-t border-gray-700 px-4 py-3 text-sm text-gray-300 md:px-6">
              <button :if={@tab == "matrix"} class="btn btn-sm btn-ghost" phx-click="tab" phx-value-tab="trace">← Back to trace</button>
              <button :if={@tab != "matrix"} id="previous-case" class="btn btn-sm btn-ghost" aria-keyshortcuts="ArrowLeft" disabled={@index == 0} phx-click="move" phx-value-step="previous"><kbd class="kbd kbd-sm">←</kbd> Previous<span class="hidden lg:inline">case</span></button>
              <div class="order-last flex w-full flex-wrap items-center justify-center gap-2 text-xs lg:order-none lg:w-auto lg:gap-3">
                <button :if={@tab != "matrix"} class="btn btn-sm btn-ghost" id="show-matrix" phx-click="matrix">Matrix</button>
                <form :if={length(@choices) > 1} id="candidate-form" phx-change="candidate">
                  <select class="select select-sm w-auto max-w-44 border-gray-700 bg-transparent" aria-label="Compare candidate" name="candidate">
                    <option :for={{run_id, label} <- @choices} value={run_id} selected={@id == run_id}>{label} · {run_id}</option>
                  </select>
                </form>
                <a href={"/runs/#{@run.id}"} class="hover:text-emerald-300 hover:underline">Run report ↗</a>
              </div>
              <button :if={@tab != "matrix"} id="next-case" class="btn btn-sm btn-ghost" aria-keyshortcuts="ArrowRight" disabled={@index >= length(@visible) - 1} phx-click="move" phx-value-step="next">Next case <kbd class="kbd kbd-sm">→</kbd></button>
            </div>
          </section>
        </div>
      </.shell>
      """
    end

    defp matrix(assigns) do
      ~H"""
      <section id="matrix" class="p-5">
        <h1 class="text-xl font-semibold">Case matrix</h1>
        <p class="mt-2 text-sm text-gray-400">Choose a case to inspect its evidence. Filters match any trial in that case.</p>
        <div class="mt-5 overflow-x-auto">
          <table class="table table-sm">
            <thead><tr><th>Case</th><th>Trial</th><th>{@left.label}</th><th>{@right.label}</th><th>Change</th></tr></thead>
            <tbody>
              <%= for item <- @cases, trial <- item.trials do %>
                <tr class="hover:bg-white/5">
                  <td><button class="font-mono text-emerald-300 hover:underline" data-id={item.id} data-trial={trial.number}
                    phx-click="inspect" phx-value-id={item.id} phx-value-trial={trial.number}>{item.id}</button></td>
                  <td>{trial.number}</td>
                  <td :for={side <- [:baseline, :challenger]} class="font-mono">
                    {cell(@report.rows[trial.key][side], @recipe)}
                  </td>
                  <td class={color(trial.outcome)}>{symbol(trial.outcome)} {trial.outcome}</td>
                </tr>
              <% end %>
            </tbody>
          </table>
        </div>
      </section>
      """
    end

    defp cell(row, recipe) do
      case Inspection.verdict(row, recipe) do
        :scored ->
          Enum.map_join(Enum.sort(row.scores), " · ", fn {metric, score} ->
            "#{metric} #{score}"
          end)

        verdict ->
          verdict
      end
    end

    defp color(:improved), do: "text-emerald-300"
    defp color(:regressed), do: "text-rose-300"
    defp color(:tied), do: "text-gray-400"
    defp color(_), do: "text-amber-300"
    defp symbol(:improved), do: "↑"
    defp symbol(:regressed), do: "↓"
    defp symbol(:tied), do: "="
    defp symbol(:error), do: "!"
    defp symbol(:unpaired), do: "?"
  end
end
