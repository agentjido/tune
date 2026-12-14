if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.StudyLive.Index do
    @moduledoc false
    use Tune.UI.Web, :live_view
    alias Tune.UI.Store

    @impl true
    def mount(_params, _session, socket) do
      counts = Enum.frequencies_by(Store.run_summaries(), & &1.study_id)
      {:ok, assign(socket, studies: Store.list_studies(), counts: counts, query: "")}
    end

    @impl true
    def handle_event("filter", %{"query" => query}, socket),
      do: {:noreply, assign(socket, query: query)}

    @impl true
    def render(assigns) do
      query = String.downcase(String.trim(assigns.query))

      visible =
        Enum.filter(assigns.studies, fn study ->
          String.contains?(
            String.downcase("#{study.name} #{study.id} #{recipe_label(study.recipe)}"),
            query
          )
        end)

      assigns = assign(assigns, :visible, visible)

      ~H"""
      <.shell title="Studies" active="studies" subtitle="Targets, cases and scores for this session.">
        <:action><.action href="/studies/new">New study</.action></:action>
        <p :if={@studies == []} class="text-gray-400">
          Create a study to configure data, scores and search. <a class="text-emerald-300 hover:underline" href="/">Browse examples →</a>
        </p>
        <form :if={@studies != []} id="study-filter" phx-submit="filter" phx-change="filter" class="mb-4">
          <input class="input w-full max-w-md" aria-label="Filter studies" type="search" value={@query} name="query" placeholder="Filter by name or recipe…" phx-debounce="150"/>
        </form>
        <p :if={@studies != [] && @visible == []} class="text-sm text-gray-400">No studies match this search.</p>
        <div :for={study <- @visible} class="flex flex-wrap items-center gap-4 border-b border-gray-800 py-5">
          <a class="min-w-44 flex-1 hover:text-emerald-300" href={"/studies/#{study.id}"}>
            <h2 class="truncate font-semibold">{study.name}</h2>
            <p class="mt-1 text-sm text-gray-400">{recipe_label(study.recipe)} · {study.id}</p>
          </a>
          <span class="text-sm text-gray-400">{Map.get(@counts, study.id, 0)} runs</span>
          <span class="text-sm text-gray-400 sm:mx-4">{Calendar.strftime(study.updated_at, "%b %d · %H:%M UTC")}</span>
          <div class="flex items-center gap-3">
            <a href={"/studies/#{study.id}/data"} class="btn btn-sm btn-ghost">Cases</a>
            <a href={"/studies/#{study.id}/run"} class="btn btn-sm text-emerald-300">Run setup →</a>
          </div>
        </div>
      </.shell>
      """
    end
  end
end
