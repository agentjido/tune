if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.StudyLive.Settings do
    @moduledoc false
    use Tune.UI.Web, :live_view

    alias Tune.UI.Store
    alias Tune.UI.TargetForm

    @impl true
    def mount(%{"id" => id}, _session, socket) do
      case Store.get_study(id) do
        nil ->
          {:ok, push_navigate(socket, to: "/studies")}

        study ->
          models =
            if study.recipe in ["structured_prompt", "saved_responses"],
              do: known_models(),
              else: []

          {:ok,
           assign(socket,
             study: study,
             form: target_form(study),
             models: models,
             error: nil,
             notice: nil
           )}
      end
    end

    defp target_form(study) do
      TargetForm.params(study.config, study.name, study.recipe) |> to_form(as: :study)
    end

    @impl true
    def handle_event("change", params, socket) do
      form = to_form(TargetForm.change(params), as: :study)
      {:noreply, assign(socket, form: form, notice: nil)}
    end

    def handle_event("save", %{"study" => params}, socket) do
      current = Store.get_study(socket.assigns.study.id)

      with {:ok, config} <- TargetForm.config(current.config, params),
           {:ok, study} <- Store.update_study(current.id, %{name: params["name"], config: config}) do
        {:noreply,
         assign(socket,
           study: study,
           form: target_form(study),
           error: nil,
           notice: "Settings saved."
         )}
      else
        {:error, error} ->
          {:noreply, assign(socket, error: error, notice: nil, form: to_form(params, as: :study))}
      end
    end

    @impl true
    def render(assigns) do
      ~H"""
      <.study_shell study={@study} current={:settings}>
        <form id="target-form" phx-change="change" phx-submit="save" class="max-w-3xl space-y-6">
          <TargetForm.fields form={@form} recipe={@study.recipe} models={@models} error={@error} />
          <p :if={@error} class="text-sm text-rose-300" role="alert">{error_message(@error)}</p>
          <div class="flex flex-wrap items-center gap-4">
            <.action type="submit" phx-disable-with="Saving…">Save settings</.action>
            <p role="status" class="text-sm text-emerald-300">{@notice}</p>
            <a href={"/studies/#{@study.id}/data"} class="text-sm text-gray-300 hover:text-emerald-300">Edit cases →</a>
          </div>
        </form>
      </.study_shell>
      """
    end
  end
end
