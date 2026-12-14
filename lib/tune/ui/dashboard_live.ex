if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.DashboardLive do
    @moduledoc false
    use Tune.UI.Web, :live_view

    alias Tune.UI.Examples
    alias Tune.UI.RunLive.Index
    alias Tune.UI.Store

    @impl true
    def mount(_params, _session, socket) do
      {:ok,
       assign(socket,
         studies: Enum.take(Store.list_studies(), 5),
         runs: Enum.take(Store.run_summaries(), 5),
         error: nil
       )}
    end

    @impl true
    def handle_event("load-example", _params, socket),
      do: open(socket, Examples.grounded_qa(), "preview")

    def handle_event("routing-demo", _params, socket),
      do: open(socket, Examples.routing(), "optimize")

    def handle_event("responses-demo", _params, socket),
      do: open(socket, Examples.responses(), "run")

    def handle_event("agent-demo", _params, socket) do
      case Examples.open_agent() do
        {:ok, runs} ->
          path = "/runs/#{runs.gepa.id}/compare?baseline=#{runs.baseline.id}&case=T-6-lookup"
          {:noreply, push_navigate(socket, to: path)}

        {:error, error} ->
          {:noreply, assign(socket, error: error)}
      end
    end

    defp open(socket, attrs, section) do
      case Store.create_study(attrs) do
        {:ok, study} -> {:noreply, push_navigate(socket, to: "/studies/#{study.id}/#{section}")}
        {:error, error} -> {:noreply, assign(socket, error: error)}
      end
    end

    @impl true
    def render(assigns) do
      ~H"""
      <.shell title="Workbench" active="dashboard" subtitle="Evaluate a target, inspect the results and verify a change.">
        <:action><.action href="/studies/new">New study</.action></:action>
        <div :if={@error} class="mb-6 text-rose-300" role="alert">{error_message(@error)}</div>
        <section class="grid overflow-hidden rounded-lg border border-gray-700 bg-white/[0.02] md:grid-cols-2">
          <div class="flex flex-col items-start justify-center gap-4 p-6 lg:p-8">
            <p class="font-mono text-sm text-emerald-300">Offline example · Support agent</p>
            <h2 class="text-2xl font-semibold tracking-tight">Did the agent check the ticket?</h2>
            <p class="max-w-md text-sm leading-6 text-gray-300">Two agents give the same answer. Only one checks the ticket. Compare three sets of scripted traces across 30 cases.</p>
            <.action id="agent-demo" phx-click="agent-demo" phx-disable-with="Scoring trials…">Compare agent runs →</.action>
          </div>
          <div class="flex flex-col justify-center gap-4 border-t border-gray-700 bg-black/15 p-6 md:border-t-0 md:border-l lg:p-8">
            <p class="font-mono text-sm text-emerald-300">T-6-lookup</p>
            <p class="text-lg font-semibold">What is the ticket status?</p>
            <div class="grid grid-cols-2 divide-x divide-gray-700 font-mono text-sm">
              <div class="space-y-2 pr-3">
                <p class="text-gray-400">Baseline</p><p>open</p>
                <p class="text-rose-300">× No lookup</p>
              </div>
              <div class="space-y-2 pl-4">
                <p class="text-gray-400">GEPA</p><p>open</p>
                <p class="text-emerald-300">✓ Lookup complete</p>
              </div>
            </div>
          </div>
        </section>
        <section class="mt-6">
          <h2 class="mb-2 text-lg font-semibold">Example gallery</h2>
          <div class="grid gap-3 md:grid-cols-3">
            <button id="routing-demo" class="rounded-md border border-gray-700 p-4 text-left hover:border-emerald-300/80" phx-click="routing-demo" phx-disable-with="Loading…">
              <span class="font-semibold">Ticket routing ↗</span>
              <span class="mt-1 block text-sm text-gray-400">Optimize an Elixir threshold and verify it offline.</span>
            </button>
            <button class="rounded-md border border-gray-700 p-4 text-left hover:border-emerald-300/80" phx-click="load-example" phx-disable-with="Loading…">
              <span class="font-semibold">Grounded QA ↗</span>
              <span class="mt-1 block text-sm text-gray-400">Preview a prompt offline. Evaluation uses a model.</span>
            </button>
            <button id="responses-demo" class="rounded-md border border-gray-700 p-4 text-left hover:border-emerald-300/80" phx-click="responses-demo" phx-disable-with="Loading…">
              <span class="font-semibold">Saved responses ↗</span>
              <span class="mt-1 block text-sm text-gray-400">Check three answers against reference text offline.</span>
            </button>
          </div>
        </section>
        <div class="mt-9 grid gap-x-12 gap-y-8 lg:grid-cols-2">
          <section>
            <div class="flex items-center justify-between border-b border-gray-700 pb-3">
              <h2 class="text-lg font-semibold">Recent studies</h2>
              <a class="text-sm text-emerald-300 hover:underline" href="/studies">All studies →</a>
            </div>
            <a :for={study <- @studies} class="block border-b border-gray-800 py-4 hover:text-emerald-300" href={"/studies/#{study.id}"}>
              <h3 class="truncate font-semibold">{study.name}</h3>
              <p class="mt-1 text-sm text-gray-400">{recipe_label(study.recipe)} · {study.id}</p>
            </a>
            <p :if={@studies == []} class="mt-4 text-sm text-gray-400">Open an example or <a class="link text-emerald-300" href="/studies/new">create a study</a>.</p>
          </section>
          <section class="min-w-0">
            <div class="flex items-center justify-between border-b border-gray-700 pb-3">
              <h2 class="text-lg font-semibold">Recent runs</h2>
              <a class="text-sm text-emerald-300 hover:underline" href="/runs">All experiments →</a>
            </div>
            <p :if={@runs == []} class="mt-4 text-sm text-gray-400">Runs will appear here.</p>
            <Index.entries runs={@runs}/>
          </section>
        </div>
      </.shell>
      """
    end
  end
end
