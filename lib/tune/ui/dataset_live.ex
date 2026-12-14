if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.DatasetLive do
    @moduledoc false
    use Tune.UI.Web, :live_view

    alias Tune.UI.Store

    @impl true
    def mount(_params, _session, socket) do
      {:ok, assign(socket, studies: Store.list_studies(), error: nil)}
    end

    @impl true
    def handle_event("copy", %{"id" => id}, socket) do
      with %{} = source <- Store.get_study(id),
           attrs = Map.take(source, [:recipe, :data, :config]),
           {:ok, copy} <- Store.create_study(Map.put(attrs, :name, source.name <> " · Copy")) do
        {:noreply, push_navigate(socket, to: "/studies/#{copy.id}/settings")}
      else
        nil -> {:noreply, assign(socket, error: "Study unavailable. Refresh the page.")}
        {:error, error} -> {:noreply, assign(socket, error: error_message(error))}
      end
    end

    @impl true
    def render(assigns) do
      ~H"""
      <.shell title="Datasets" active="datasets" subtitle="Each study owns its cases. Copy a study to reuse its data and settings without changing the original.">
        <:action><.action href="/studies/new">New study</.action></:action>
        <p :if={@error} role="alert" class="mb-4 text-rose-300">{@error}</p>
        <p :if={@studies == []} class="text-gray-400">No datasets yet. <a class="link text-emerald-300" href="/">Start from an example</a></p>
        <div :for={study <- @studies} class="flex flex-wrap items-center justify-between gap-4 border-b border-gray-800 py-5">
          <a href={"/studies/#{study.id}/data"} class="min-w-40 flex-1 hover:text-emerald-300">
            <h2 class="truncate text-lg font-semibold">{study.name}</h2>
            <p class="mt-1 text-sm text-gray-400">{recipe_label(study.recipe)} · {study.id}</p>
          </a>
          <div class="flex gap-4 sm:gap-8">
            <p :for={split <- (if replay?(study), do: [:test], else: [:train, :validation, :test])} class="text-xs capitalize text-gray-400">
              {split}<span class="block font-mono text-base text-gray-200">{length(study.data[split] || [])}</span>
            </p>
          </div>
          <div class="flex basis-full items-center gap-3 md:ml-5 md:basis-auto">
            <a href={"/studies/#{study.id}/data"} class="btn btn-sm btn-ghost text-emerald-300">Edit cases</a>
            <button type="button" class="btn btn-sm" phx-click="copy" phx-value-id={study.id} phx-disable-with="Copying…">Copy study</button>
          </div>
        </div>
      </.shell>
      """
    end
  end
end
