if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.StudyLive.Metrics do
    @moduledoc false
    use Tune.UI.Web, :live_view

    alias Tune.UI.Store

    @reference [
      {"normalized_match", "Normalized match", "Ignore case, punctuation and extra spaces."},
      {"token_f1", "Token F1", "Measure word overlap with the reference. Repeated words count."}
    ]
    @exact {"exact_match", "Exact match", "Check the typed output against its label."}
    @judges [
      {"retrieval", "Both retrieval judges",
       "Check answer support and context ranking. Uses model calls."},
      {"faithfulness", "Faithfulness",
       "Check the answer against the retrieved context. Uses model calls."},
      {"context_precision", "Context precision",
       "Check the order of relevant context. Uses model calls."}
    ]

    @impl true
    def mount(%{"id" => id}, _session, socket) do
      case Store.get_study(id) do
        nil -> {:ok, push_navigate(socket, to: "/studies")}
        study -> {:ok, load(socket, study, nil)}
      end
    end

    defp load(socket, study, notice) do
      assign(socket,
        study: study,
        options: options(study),
        setup: run_setup(study, :evaluate),
        error: nil,
        notice: notice,
        form: to_form(study.config, as: :metrics)
      )
    end

    defp options(%{recipe: "structured_prompt", config: %{"output_type" => "string"}}),
      do: [@exact | @reference]

    defp options(%{recipe: "structured_prompt"}), do: [@exact]
    defp options(%{recipe: "saved_responses"}), do: @judges ++ @reference
    defp options(_), do: []

    @impl true
    def handle_event("save", %{"metrics" => params}, socket) do
      study = Store.get_study(socket.assigns.study.id)
      params = Map.take(params, ~w(metric assertion value))
      config = Map.merge(study.config, params)

      case Store.update_study(study.id, %{config: config}) do
        {:ok, updated} ->
          {:noreply, load(socket, updated, "Metrics saved.")}

        {:error, error} ->
          {:noreply,
           assign(socket, error: error, notice: nil, form: to_form(config, as: :metrics))}
      end
    end

    @impl true
    def render(assigns) do
      ~H"""
      <.study_shell study={@study} current={:metrics}>
        <div class="grid items-start gap-8 lg:grid-cols-[minmax(0,1.7fr)_minmax(0,1fr)]">
          <form :if={@options != []} id="metrics" phx-submit="save" class="space-y-6">
            <fieldset class="space-y-2">
              <legend class="mb-3 text-lg font-semibold">{if @study.recipe == "structured_prompt", do: "Optimization objective", else: "Evaluation metrics"}</legend>
              <label :for={{id, name, explanation} <- @options} class="flex cursor-pointer items-start gap-3 rounded-lg border border-gray-700 p-4 has-checked:border-emerald-300/60 has-checked:bg-emerald-300/5">
                <input type="radio" name="metrics[metric]" value={id} checked={@form[:metric].value == id} class="radio radio-sm mt-0.5 checked:text-emerald-300" />
                <span><strong class="font-semibold">{name}</strong><span class="mt-1 block text-sm text-gray-400">{explanation}</span></span>
              </label>
            </fieldset>
            <fieldset :if={@study.recipe == "structured_prompt" && @study.config["output_type"] == "string"}>
              <legend class="text-lg font-semibold">Text assertion</legend>
              <p class="mt-1 mb-4 text-sm text-gray-400">Report this check separately. Only the objective selects a candidate.</p>
              <div class="flex flex-wrap gap-3">
                <select aria-label="Text assertion" name="metrics[assertion]" class="select w-auto">
                  <option :for={{id, label} <- [{"none", "None"}, {"prefix", "Starts with"}, {"suffix", "Ends with"}, {"contains", "Contains"}, {"excludes", "Excludes"}]} value={id} selected={id == @form[:assertion].value}>{label}</option>
                </select>
                <input name="metrics[value]" value={@form[:value].value} class="input min-w-40 flex-1" aria-label="Assertion value" placeholder="Case-sensitive text" />
              </div>
            </fieldset>
            <p :if={@error} class="text-rose-300" role="alert">{error_message(@error)}</p>
            <div class="flex items-center gap-3">
              <.action type="submit" phx-disable-with="Saving…">Save metrics</.action>
              <p role="status" class="text-sm text-emerald-300">{@notice}</p>
            </div>
          </form>
          <section :if={@options == []} class="space-y-4">
            <h2 class="text-lg font-semibold">Recipe checks</h2>
            <div :if={@study.recipe == "agent_traces"} class="space-y-4 text-sm leading-6 text-gray-300">
              <p><strong class="text-gray-100">Answer</strong> · The response must match the reference exactly.</p>
              <p><strong class="text-gray-100">Tool policy</strong> · Check required and forbidden tools, order and maximum calls.</p>
              <p><strong class="text-gray-100">Success</strong> · Every required tool must finish successfully.</p>
              <p><strong class="text-gray-100">Completion</strong> · The trace must finish and pass all checks. Missing evidence prevents a verdict.</p>
              <a class="link text-emerald-300" href={"/studies/#{@study.id}/data"}>Edit rules in the expected values</a>
            </div>
            <p :if={@study.recipe == "routing"}>Accuracy is the fraction of tickets assigned the expected label. Grid search maximizes accuracy.</p>
            <p :if={@study.recipe not in ["routing", "agent_traces"]}>The registered application recipe defines the scores and selection rules.</p>
          </section>
          <aside class="min-w-0 space-y-4 rounded-lg border border-gray-700 bg-white/[0.02] p-5">
            <h2 class="text-lg font-semibold">Saved configuration</h2>
            <p :if={@setup.error} role="alert">{error_message(@setup.error)}</p>
            <code :if={!@setup.error} class="block break-words text-sm text-emerald-300">{Enum.join(@setup.scores, " · ")}</code>
            <p class="text-sm leading-6 text-gray-400">Changes apply to future runs. Earlier results keep the checks used at execution.</p>
            <a class="btn btn-sm" href={"/studies/#{@study.id}/run"}>Set up a run →</a>
          </aside>
        </div>
      </.study_shell>
      """
    end
  end
end
