if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.StudyLive.New do
    @moduledoc false
    use Tune.UI.Web, :live_view
    alias Tune.UI.Registry
    alias Tune.UI.Store
    alias Tune.UI.TargetForm

    @impl true
    def mount(query, _session, socket) do
      recipes = Registry.all()
      recipe = Enum.find(recipes, hd(recipes), &(&1.id() == query["recipe"]))
      initial = assign(socket, recipes: recipes, prefill: query["model"])
      {:ok, select(initial, recipe, nil)}
    end

    defp select(socket, recipe, name) do
      config = recipe.default_config()
      params = TargetForm.params(config, name || recipe.label(), recipe.id())
      model = socket.assigns.prefill

      params =
        if is_binary(model) and byte_size(model) in 1..512 and is_map_key(config, "model"),
          do: Map.put(params, "model", model),
          else: params

      assign(socket,
        recipe: recipe,
        form: to_form(params, as: :study),
        models: if(Map.has_key?(config, "model"), do: known_models(), else: []),
        error: nil
      )
    end

    @impl true
    def handle_event("change", event, socket) do
      params = TargetForm.change(event)
      previous = socket.assigns.recipe

      case Registry.fetch(params["recipe"]) do
        {:ok, recipe} when recipe != previous ->
          name = if params["name"] != previous.label(), do: params["name"]
          {:noreply, select(socket, recipe, name)}

        _ ->
          {:noreply, assign(socket, form: to_form(params, as: :study))}
      end
    end

    def handle_event("save", %{"study" => params}, socket) do
      with {:ok, recipe} <- Registry.fetch(params["recipe"]),
           {:ok, config} <- TargetForm.config(recipe.default_config(), params),
           {:ok, study} <-
             Store.create_study(%{
               name: params["name"],
               recipe: recipe.id(),
               config: config,
               data: %{train: [], validation: [], test: []}
             }) do
        {:noreply, push_navigate(socket, to: "/studies/#{study.id}")}
      else
        {:error, error} ->
          {:noreply, assign(socket, error: error, form: to_form(params, as: :study))}
      end
    end

    @impl true
    def render(assigns) do
      ~H"""
      <.shell title="New study" active="studies" subtitle="Choose what to evaluate. You can add cases and select metrics after you create the study.">
        <form id="new-study" phx-change="change" phx-submit="save" class="grid items-start gap-7 lg:grid-cols-[minmax(14rem,1fr)_minmax(0,2fr)]">
          <aside class="space-y-3">
            <label class="block text-sm font-medium">Recipe
              <select class="select mt-1.5 w-full" name="study[recipe]">
                <option :for={recipe <- @recipes} value={recipe.id()} selected={@recipe == recipe}>{recipe.label()}</option>
              </select>
            </label>
            <p class="text-sm leading-6 text-gray-300">{@recipe.description()}</p>
            <p class="text-sm text-gray-400">Creating a study makes no model calls.</p>
          </aside>
          <div class="min-w-0 space-y-6 lg:border-l lg:border-gray-700 lg:pl-8">
            <TargetForm.fields form={@form} models={@models} recipe={@recipe.id()} error={@error}/>
            <p :if={@error} class="text-sm text-rose-300" role="alert">{error_message(@error)}</p>
            <.action type="submit" phx-disable-with="Creating…">Create study</.action>
          </div>
        </form>
      </.shell>
      """
    end
  end
end
