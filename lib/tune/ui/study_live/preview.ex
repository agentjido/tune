if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.StudyLive.Preview do
    @moduledoc false
    use Tune.UI.Web, :live_view
    alias Tune.UI.Recipes.Routing
    alias Tune.UI.Registry
    alias Tune.UI.Store
    alias Tune.UI.Study

    @impl true
    def mount(%{"id" => id}, _session, socket) do
      case Store.get_study(id) do
        nil ->
          {:ok, push_navigate(socket, to: "/studies")}

        study ->
          socket =
            assign(socket,
              study: study,
              draft: study,
              error: nil,
              notice: nil,
              prepared: nil,
              preview: nil,
              form: nil,
              index: 0,
              staged: nil
            )

          {:ok, initial(socket, study)}
      end
    end

    defp initial(socket, %{recipe: id} = study) when id in ["agent_traces", "saved_responses"] do
      show_saved(socket, study, 0)
    end

    defp initial(socket, study) do
      with {:ok, recipe} <- Registry.fetch(study.recipe),
           {:ok, input} <- recipe.preview_input(study) do
        params = initial_params(study, input)
        prepare(socket, study, params, input)
      else
        {:error, error} ->
          assign(socket, error: error, form: to_form(initial_params(study, nil), as: :preview))
      end
    end

    defp initial_params(%{recipe: "structured_prompt", config: config}, input) do
      %{
        "input" => input && input[config["input_name"]],
        "instructions" => config["instructions"],
        "adapter" => config["adapter"]
      }
    end

    defp initial_params(%{recipe: "routing", config: config}, input),
      do: %{"risk" => input, "threshold" => config["threshold"]}

    defp initial_params(_, _), do: %{}

    @impl true
    def handle_event("render", %{"preview" => params}, socket) do
      study = socket.assigns.study

      case draft(study, params) do
        {:ok, updated, input} ->
          {:noreply, prepare(socket, updated, params, input)}

        {:error, error} ->
          {:noreply,
           assign(socket,
             error: error,
             prepared: nil,
             preview: nil,
             staged: nil,
             notice: nil,
             form: to_form(params, as: :preview)
           )}
      end
    end

    def handle_event("saved", %{"row" => index}, socket) do
      case Integer.parse(index) do
        {n, ""} when n >= 0 -> {:noreply, show_saved(socket, socket.assigns.study, n)}
        _ -> {:noreply, socket}
      end
    end

    def handle_event("add", _, %{assigns: %{staged: %{} = row}} = socket) do
      study = Store.get_study(socket.assigns.study.id)

      with :ok <- same_signature(study, socket.assigns.study),
           :ok <- unused(study, row),
           data = Map.update(study.data, :train, [row], &(&1 ++ [row])),
           {:ok, updated} <- Store.update_study(study.id, %{data: data}) do
        {:noreply, assign(socket, study: updated, notice: "Training case added.", error: nil)}
      else
        {:error, error} -> {:noreply, assign(socket, error: error, notice: nil)}
      end
    end

    defp same_signature(current, original) do
      fields = ~w(input_name output_name output_type)

      if current.recipe == original.recipe and
           Map.take(current.config, fields) == Map.take(original.config, fields),
         do: :ok,
         else:
           Tune.Input.invalid("The target changed. Reload this page and preview the case again.")
    end

    defp unused(study, row) do
      taken = for {_role, rows} <- study.data, item <- rows, do: item.inputs

      if row.inputs in taken,
        do: Tune.Input.invalid("This input is already in a split."),
        else: :ok
    end

    defp show_saved(socket, study, index) do
      rows = Map.get(study.data, :test, [])
      row = Enum.at(rows, index)
      record = if is_struct(row, Tune.Replay), do: Tune.Replay.to_map(row), else: row

      assign(socket,
        index: index,
        preview: record && Tune.JSON.pretty_encode!(record),
        saved: rows
      )
    end

    defp draft(%{recipe: "structured_prompt"} = study, params) do
      config = Map.merge(study.config, Map.take(params, ["instructions", "adapter"]))

      with {:ok, updated} <- Study.update(study, %{config: config}) do
        {:ok, updated, %{config["input_name"] => params["input"]}}
      end
    end

    defp draft(%{recipe: "routing"} = study, params) do
      with {risk, ""} when risk in 0..100 <- Integer.parse(params["risk"] || ""),
           {threshold, ""} when threshold in 0..100 <- Integer.parse(params["threshold"] || "") do
        {:ok, put_in(study.config["threshold"], threshold), risk}
      else
        _ -> Tune.Input.invalid("Use whole numbers from 0 to 100.")
      end
    end

    defp draft(_, _), do: Tune.Input.invalid("Use a registered recipe to preview a case.")

    defp prepare(socket, %{recipe: "routing"} = study, params, risk) do
      preview = Routing.route(%{threshold: study.config["threshold"]}, risk)

      assign(socket,
        draft: study,
        form: to_form(params, as: :preview),
        preview: preview,
        error: nil
      )
    end

    defp prepare(socket, study, params, input) do
      socket =
        assign(socket,
          draft: study,
          form: to_form(params, as: :preview),
          notice: nil,
          prepared: nil,
          staged: nil,
          error: nil
        )

      with {:ok, recipe} <- Registry.fetch(study.recipe),
           {:ok, pipeline} <- recipe.build(study),
           {:ok, prepared} <- Tune.preview(pipeline, input),
           {:ok, staged} <- stage(study, input, params["expected"]) do
        assign(socket, prepared: prepared, staged: staged)
      else
        {:error, error} -> assign(socket, error: error)
      end
    end

    defp stage(_, _, expected) when expected in [nil, ""], do: {:ok, nil}

    defp stage(%{config: config}, input, expected) do
      decoded =
        if config["output_type"] == "string", do: {:ok, expected}, else: JSON.decode(expected)

      case {config["output_type"], decoded} do
        {"string", {:ok, s}} when is_binary(s) -> example(config, input, s)
        {"integer", {:ok, n}} when is_integer(n) -> example(config, input, n)
        {"float", {:ok, n}} when is_number(n) -> example(config, input, n / 1)
        {"boolean", {:ok, b}} when is_boolean(b) -> example(config, input, b)
        _ -> Tune.Input.invalid("Expected output must be a #{config["output_type"]}.")
      end
    end

    defp example(config, input, expected),
      do: {:ok, %{inputs: input, labels: %{config["output_name"] => expected}}}

    @impl true
    def render(assigns) do
      ~H"""
      <.study_shell study={@study} current={:preview}>
        <div class="mb-6 flex flex-wrap items-center justify-between gap-3 text-sm">
          <p class="text-gray-300">Preview locally. No model calls. Draft changes do not change the saved target.</p>
          <a class="text-emerald-300 hover:underline" href={"/studies/#{@study.id}/data"}>Edit cases →</a>
        </div>
        <p :if={@error} role="alert" class="mb-4 text-rose-300">{error_message(@error)}</p>
        <section :if={replay?(@study)} class="space-y-4">
          <h2 class="text-lg font-semibold">Saved trial</h2>
          <p :if={@saved == []}>Add saved rows on the Cases tab.</p>
          <form :if={@saved != []} id="saved-trial" phx-change="saved">
            <select aria-label="Saved row" name="row" class="select font-mono">
              <option :for={{item, n} <- Enum.with_index(@saved)} value={n} selected={n == @index}>{item.id || n}{if item.metadata[:trial], do: " · Trial #{item.metadata.trial}"}</option>
            </select>
          </form>
          <pre :if={@preview} class="max-h-[32rem] overflow-auto rounded-lg border border-gray-700 bg-black/20 p-5 text-sm">{@preview}</pre>
        </section>
        <div :if={!replay?(@study)} class="grid items-start gap-6 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.2fr)]">
          <div class="min-w-0 space-y-4">
            <form :if={@study.recipe in ["structured_prompt", "routing"]} id="preview-form" class="space-y-4" phx-submit="render">
              <div :if={@study.recipe == "structured_prompt"} class="space-y-4">
                <label class="block text-sm">Instructions
                  <textarea class="textarea mt-1.5 w-full font-mono" name="preview[instructions]" rows="4">{@form[:instructions].value}</textarea>
                </label>
                <label class="block text-sm">Input
                  <textarea class="textarea mt-1.5 w-full font-mono" name="preview[input]" rows="4" required>{@form[:input].value}</textarea>
                </label>
                <div class="flex flex-wrap gap-4">
                  <label class="text-sm">Adapter
                    <select class="select mt-1.5 block w-full" name="preview[adapter]">
                      <option :for={a <- ~w(chat json xml)} value={a} selected={a == @form[:adapter].value}>{a}</option>
                    </select>
                  </label>
                  <label class="min-w-0 flex-1 text-sm">Expected output ({@study.config["output_type"]})
                    <input class="input mt-1.5 w-full" placeholder="Optional label" name="preview[expected]" value={@form[:expected].value}/>
                  </label>
                </div>
              </div>
              <div :if={@study.recipe == "routing"} class="grid gap-4 sm:grid-cols-2">
                <label :for={{field, label} <- [risk: "Ticket risk", threshold: "Review threshold"]} class="text-sm">{label}
                  <input class="input mt-1.5 w-full" type="number" min="0" max="100" name={@form[field].name} value={@form[field].value} required/>
                </label>
              </div>
              <.action type="submit">{if @study.recipe == "routing", do: "Try threshold", else: "Render prompt"}</.action>
            </form>
            <div :if={@staged} class="space-y-2 text-sm">
              <p>Previewed case · <code class="break-all">{inspect(@staged, printable_limit: 200)}</code></p>
              <button type="button" class="btn btn-sm" id="add-example" phx-click="add">Add previewed case to training</button>
              <p role="status" class="text-emerald-300">{@notice}</p>
            </div>
          </div>
          <section :if={@study.recipe == "routing" && @preview} class="rounded-lg border border-gray-700 bg-white/[0.02] p-6">
            <h2 class="text-sm text-gray-400">Route</h2>
            <p class="mt-2 font-mono text-2xl text-emerald-300">{@preview}</p>
          </section>
          <section :if={@prepared} id="messages" class="min-w-0 space-y-4 rounded-lg border border-gray-700 p-5">
            <h2 class="text-lg font-semibold">Rendered messages</h2>
            <article :for={message <- @prepared.context.messages} class="space-y-2 border-t border-gray-700 pt-4">
              <h3 class="font-mono text-sm text-emerald-300">{message.role}</h3>
              <pre class="whitespace-pre-wrap text-sm wrap-anywhere">{Enum.map_join(message.content, "", & &1.text)}</pre>
            </article>
          </section>
        </div>
        <details class="mt-6 rounded-lg border border-gray-700 p-5">
          <summary class="cursor-pointer font-semibold">Equivalent pipeline</summary>
          <p class="mt-3 text-sm text-gray-400">In IEx, use the same VM as this Workbench. This builds the pipeline without running it.</p>
          <pre id="pipeline" class="mt-3 overflow-auto font-mono text-sm text-gray-300"><code>{pipeline_text(@study, @draft)}</code></pre>
        </details>
      </.study_shell>
      """
    end

    defp pipeline_text(study, draft) do
      changes =
        draft.config
        |> Map.take(~w(instructions adapter threshold))
        |> Map.reject(fn {key, value} -> study.config[key] == value end)

      update =
        if map_size(changes) == 0 do
          ""
        else
          "config = Map.merge(study.config, #{inspect(changes, printable_limit: :infinity)})\n" <>
            "{:ok, study} = Tune.UI.Study.update(study, %{config: config})\n"
        end

      """
      study = Tune.UI.Store.get_study(#{inspect(study.id)})
      {:ok, recipe} = Tune.UI.Registry.fetch(study.recipe)
      #{update}{:ok, pipeline} = recipe.build(study)
      """
    end
  end
end
