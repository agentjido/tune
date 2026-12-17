if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.RunLive.Index do
    @moduledoc false
    use Tune.UI.Web, :live_view

    alias Tune.UI.Store

    @impl true
    def mount(params, _session, socket) do
      runs = Store.run_summaries()
      if connected?(socket), do: refresh(runs)

      {:ok,
       assign(socket,
         runs: runs,
         query: if(is_binary(params["q"]), do: params["q"], else: ""),
         comparisons: Store.comparisons(),
         mode: "",
         status: "",
         candidate: params["candidate"],
         error: nil
       )}
    end

    @impl true
    def handle_event("filter", params, socket) do
      {:noreply,
       assign(socket, query: params["query"], mode: params["mode"], status: params["status"])}
    end

    def handle_event("pair", %{"baseline" => baseline, "candidate" => candidate}, socket) do
      left = Store.get_run(baseline)
      right = Store.get_run(candidate)

      case Tune.UI.Inspection.pair(left, right) do
        {:ok, _} ->
          {:noreply, push_navigate(socket, to: "/runs/#{right.id}/compare?baseline=#{left.id}")}

        {:error, reason} ->
          {:noreply, assign(socket, candidate: candidate, error: reason)}
      end
    end

    @impl true
    def handle_info(:refresh, socket) do
      runs = Store.run_summaries()
      refresh(runs)
      {:noreply, assign(socket, runs: runs)}
    end

    defp refresh(runs) do
      if Enum.any?(runs, &(&1.status in [:queued, :running])),
        do: Process.send_after(self(), :refresh, 500)
    end

    @impl true
    def render(assigns) do
      visible = Enum.filter(assigns.runs, &matches?(&1, assigns))
      evaluations = Enum.filter(visible, & &1.evaluation?)
      ids = MapSet.new(visible, & &1.id)

      recent =
        Enum.filter(
          assigns.comparisons,
          &(MapSet.member?(ids, &1.base.id) or MapSet.member?(ids, &1.candidate.id))
        )

      assigns =
        assign(assigns, visible: visible, evaluations: evaluations, recent: Enum.take(recent, 4))

      ~H"""
      <.shell title="Experiments" active="runs" subtitle="Run history across all studies in this session.">
        <:action><.action href="/studies/new">New study</.action></:action>
        <form id="experiment-filter" phx-change="filter" phx-submit="filter" class="mb-5 flex flex-wrap items-center gap-3">
          <input type="search" aria-label="Filter runs" name="query" placeholder="Find a study or run…" phx-debounce="150" class="input min-w-40 flex-1" value={@query} />
          <select class="select w-auto" aria-label="Mode" name="mode">
            <option value="">All modes</option>
            <option :for={key <- [:evaluate, :tune, :compare, :verify]} value={key} selected={@mode == to_string(key)}>{mode_label(key)}</option>
          </select>
          <select class="select w-auto" aria-label="Status" name="status">
            <option value="">All statuses</option>
            <option :for={key <- ~w(queued running completed partial failed cancelled)} value={key} selected={@status == key}>{String.capitalize(key)}</option>
          </select>
        </form>
        <p :if={@runs == []} class="text-gray-400">No runs yet. <a href="/" class="link text-emerald-300">Try an example</a></p>
        <p :if={@runs != [] && @visible == []} class="text-gray-400">No runs match these filters.</p>
        <section :if={@evaluations != []} class="mb-6 space-y-3 rounded-lg border border-gray-700 bg-white/[0.02] p-5">
          <h2 class="font-semibold">Compare saved evaluations</h2>
          <p class="text-sm text-gray-400">Choose two runs with matching inputs, labels and scores. This comparison makes no new calls.</p>
          <p :if={length(@evaluations) == 1} class="text-sm text-amber-200">A second evaluation is required. Check the filters or run the study again.</p>
          <form :if={length(@evaluations) >= 2} id="pair-form" phx-submit="pair" class="grid items-end gap-4 md:grid-cols-[1fr_1fr_auto]">
            <label :for={key <- ~w(baseline candidate)} class="min-w-0 text-sm">
              {String.capitalize(key)}
              <select name={key} class="select mt-1.5 block w-full" required>
                <option value="">Select an evaluation</option>
                <option :for={run <- @evaluations} value={run.id} selected={key == "candidate" && run.id == @candidate}>
                  {run.name}{if run.revision, do: " · #{run.revision}"} · {Enum.join(run.splits, ", ")} · {run.id}
                </option>
              </select>
            </label>
            <.action type="submit">Compare runs →</.action>
          </form>
          <p :if={@error} role="alert" class="text-sm text-rose-300">{@error}</p>
        </section>
        <section :if={@recent != []} class="mb-6 space-y-2">
          <h2 class="font-semibold">Recent comparisons</h2>
          <a :for={entry <- @recent} href={entry.path} class="flex flex-wrap items-center justify-between gap-2 text-sm hover:text-emerald-300">
            <span class="wrap-anywhere">{entry.candidate.name} · {entry.base.revision || entry.base.id} → {entry.candidate.revision || entry.candidate.id}</span>
            <span class="font-mono text-xs text-gray-400">{entry.base.id} → {entry.candidate.id} ↗</span>
          </a>
        </section>
        <.entries runs={@visible} />
      </.shell>
      """
    end

    defp matches?(run, opts) do
      text = String.downcase("#{run.name} #{run.revision} #{run.id} #{run.study_id}")
      query = String.downcase(String.trim(opts.query))

      matches =
        if Regex.match?(~r/^study-\d+$/, query),
          do: query == run.study_id,
          else: String.contains?(text, query)

      matches and
        opts.mode in ["", to_string(run.mode)] and opts.status in ["", to_string(run.status)]
    end

    attr(:runs, :list, required: true)

    @spec entries(map()) :: Phoenix.LiveView.Rendered.t()
    def entries(assigns) do
      ~H"""
      <div class="divide-y divide-gray-800">
        <a :for={run <- @runs} href={"/runs/#{run.id}"} class="group flex items-center justify-between gap-4 py-4 hover:bg-white/[0.03]">
          <div class="min-w-0">
            <h3 class="truncate font-semibold group-hover:text-emerald-300">{run.name}</h3>
            <p class="mt-1 text-sm wrap-anywhere text-gray-400">{mode_label(run.mode)}{if run.revision, do: " · #{run.revision}"} · <span class="font-mono">{run.id}</span> · {Calendar.strftime(run.inserted_at, "%H:%M UTC")}</p>
          </div>
          <div class="flex shrink-0 flex-col items-end gap-1 text-right text-sm sm:block">
            <span :if={is_number(run.score)} class="mr-2 font-mono">Score {number(run.score)}</span>
            <span class={["badge badge-soft badge-sm", badge(run.status)]}>{run.status}</span>
            <p :if={run.status == :partial} class="text-amber-300">{run.partial_reason}</p>
          </div>
        </a>
      </div>
      """
    end

    defp mode_label(:evaluate), do: "Evaluation"
    defp mode_label(:tune), do: "Search"
    defp mode_label(:compare), do: "Comparison"
    defp mode_label(:verify), do: "Verification"

    defp number(value) when is_float(value), do: Float.round(value, 4)
    defp number(value), do: value

    defp badge(:completed), do: "badge-success"
    defp badge(:partial), do: "badge-warning"
    defp badge(:failed), do: "badge-error"
    defp badge(:running), do: "badge-info"
    defp badge(_status), do: "badge-ghost"
  end
end
