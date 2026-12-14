if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.StudyLive.Run do
    @moduledoc false
    use Tune.UI.Web, :live_view
    alias Tune.UI.RunLive.Index
    alias Tune.UI.Runner
    alias Tune.UI.Store

    @training_only_strategies ~w(labeled_few_shot bootstrap_few_shot knn_few_shot)
    @modes %{"evaluate" => :evaluate, "tune" => :tune, "verify" => :verify}

    @impl true
    def mount(%{"id" => id}, _session, socket) do
      case Store.get_study(id) do
        nil ->
          {:ok, push_navigate(socket, to: "/studies")}

        study ->
          page = socket.assigns[:live_action] || :run

          if page != :run and replay?(study) do
            {:ok, push_navigate(socket, to: "/studies/#{id}/run")}
          else
            {:ok, setup(socket, study, page)}
          end
      end
    end

    defp setup(socket, study, page) do
      mode = %{optimize: :tune, verify: :verify}[page]

      runs =
        Store.run_summaries()
        |> Enum.filter(&(&1.study_id == study.id and (mode == nil or mode == &1.mode)))

      assign(socket,
        study: study,
        page: page,
        preflight: preflight(study),
        error: nil,
        runs: runs
      )
    end

    @impl true
    def handle_event("start", %{"mode" => mode} = params, socket) when is_map_key(@modes, mode) do
      opts = if params["split"], do: [split: params["split"]], else: []
      start(socket, Map.fetch!(@modes, mode), opts)
    end

    def handle_event("compare", %{"split" => split}, socket) do
      source = socket.assigns.preflight.comparison
      start(socket, :compare, split: split, from: source && source.source_id)
    end

    defp start(socket, mode, opts) do
      case Runner.start(socket.assigns.study, mode, opts) do
        {:ok, run} -> {:noreply, push_navigate(socket, to: "/runs/#{run.id}")}
        {:error, error} -> {:noreply, assign(socket, error: error)}
      end
    end

    @impl true
    def render(assigns) do
      ~H"""
      <.study_shell study={@study} current={@page}>
        <p :if={@error} class="mb-6 text-rose-300" role="alert">{error_message(@error)}</p>
        <div class="grid items-start gap-6 lg:grid-cols-[minmax(0,1.6fr)_minmax(0,1fr)]">
          <div class="min-w-0 space-y-6">
            <.evaluate :if={@page == :run} study={@study} preflight={@preflight} />
            <.search :if={@page in [:run, :optimize] && !replay?(@study)} study={@study} preflight={@preflight} page={@page} />
            <.verify :if={@page == :verify} study={@study} preflight={@preflight} />
            <.compare_form :if={@page != :verify && @preflight.comparison} comparison={@preflight.comparison} />
          </div>
          <section class="min-w-0">
            <div class="flex items-center justify-between gap-3 border-b border-gray-700 pb-3">
              <h2 class="text-lg font-semibold">Run history</h2>
              <a class="text-sm text-emerald-300 hover:underline" href={"/runs?q=#{@study.id}"}>Compare runs →</a>
            </div>
            <p :if={@runs == []} class="py-5 text-sm text-gray-400">No runs in this view yet.</p>
            <Index.entries runs={@runs} />
          </section>
        </div>
      </.study_shell>
      """
    end

    defp evaluate(assigns) do
      ~H"""
      <section class="space-y-4 rounded-lg border border-gray-700 bg-white/[0.02] p-5">
        <h2 class="text-xl font-semibold">{%{"saved_responses" => "Evaluate saved answers", "agent_traces" => "Evaluate agent traces"}[@study.recipe] || "Evaluate"}</h2>
        <p :if={@preflight.local_score} class="text-sm text-gray-300">No model calls. Tune compares each response with the reference text.</p>
        <p :if={@study.recipe == "saved_responses" && !@preflight.local_score} class="text-sm text-amber-200">The judges call the configured model. Tune does not generate new answers.</p>
        <p :if={@study.recipe == "agent_traces"} class="text-sm text-gray-300">Replay {@study.config["revision"]} traces locally. This does not rerun the agent.</p>
        <p :if={@study.config["model"] && !@preflight.local_score} class="text-sm text-gray-300">
          {if @study.recipe == "saved_responses", do: "Judge model", else: "Target model"} · <code class="break-all">{@study.config["model"]}</code>
        </p>
        <.setup_details setup={@preflight.evaluate} counts={@preflight.counts} />
        <p :if={@preflight.splits == []} class="text-sm text-amber-200">
          {if replay?(@study), do: "Add saved test rows before evaluation.", else: "Add test, validation, or training data before evaluation."}
          <a class="link" href={"/studies/#{@study.id}/data"}>Add rows</a>
        </p>
        <form id="evaluate" phx-submit="start" class="flex flex-wrap items-end gap-3">
          <input type="hidden" name="mode" value="evaluate" />
          <label class="block">
            <span class="mb-1.5 block text-sm">Evaluation data</span>
            <select class="select h-9 w-full" name="split" disabled={@preflight.splits == []}>
              <option :if={@preflight.splits == []}>No rows</option>
              <option :for={role <- @preflight.splits} value={role}>{role} · {@preflight.counts[role]} rows</option>
            </select>
          </label>
          <.action type="submit" disabled={@preflight.splits == [] || @preflight.evaluate.error != nil} phx-disable-with="Starting…">Start evaluation</.action>
        </form>
      </section>
      """
    end

    defp search(assigns) do
      ~H"""
      <section class="space-y-4 rounded-lg border border-gray-700 bg-white/[0.02] p-5">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h2 class="text-xl font-semibold">Optimize</h2>
          <a class="text-sm text-emerald-300 hover:underline" href={"/studies/#{@study.id}/settings"}>Edit search settings →</a>
        </div>
        <p :if={@study.recipe == "routing"} class="text-sm leading-6 text-gray-300">
          Route tickets to review when risk reaches <strong>{@study.config["threshold"]}</strong>.
          Grid search tests {Enum.join(@study.config["choices"], ", ")} on validation cases.
        </p>
        <p :if={@study.config["strategy"]} class="text-sm">Search strategy · <code>{@study.config["strategy"]}</code></p>
        <.setup_details setup={@preflight.tune} counts={@preflight.counts} />
        <.issue study={@study} issue={@preflight.tune_issue}/>
        <p class="text-sm text-gray-400">The search returns a candidate. Verification runs a new search and checks the result on separate data.</p>
        <div class="flex flex-wrap items-center gap-3">
          <.action id="optimize" type="button" disabled={@preflight.tune_issue != nil || @preflight.tune.error != nil} phx-click="start" phx-value-mode="tune" phx-disable-with="Starting…">Start tuning</.action>
          <a class="btn btn-sm btn-ghost" href={"/studies/#{@study.id}/verify"}>Verify a search →</a>
        </div>
      </section>
      """
    end

    defp verify(assigns) do
      ~H"""
      <section class="space-y-5 rounded-lg border border-gray-700 bg-white/[0.02] p-5">
        <h2 class="text-xl font-semibold">Verify a search</h2>
        <p class="text-sm leading-6 text-gray-300">Use distinct inputs and IDs in each split. Tune shares the model budget across all stages.</p>
        <ol class="space-y-3 text-sm">
          <li><span class="mr-2 font-mono text-emerald-300">01</span> Run a fresh search with the current settings.</li>
          <li><span class="mr-2 font-mono text-emerald-300">02</span> Compare both targets again on {@preflight.counts.validation} validation cases. A tie keeps the baseline.</li>
          <li><span class="mr-2 font-mono text-emerald-300">03</span> Evaluate only the selected target on {@preflight.counts.test} test cases.</li>
        </ol>
        <.setup_details setup={@preflight.tune} counts={@preflight.counts} />
        <.issue study={@study} issue={@preflight.verify_issue} />
        <.action id="verify" type="button" disabled={@preflight.verify_issue != nil || @preflight.tune.error != nil} phx-click="start" phx-value-mode="verify" phx-disable-with="Starting…">Start verification</.action>
      </section>
      """
    end

    defp issue(assigns) do
      ~H"""
      <p :if={@issue} class="text-sm text-amber-200">
        {@issue} <a class="link" href={"/studies/#{@study.id}/data"}>Add rows</a>
      </p>
      """
    end

    defp preflight(study) do
      counts = Map.new([:train, :validation, :test], &{&1, length(study.data[&1] || [])})
      issue = tune_issue(study, counts)

      missing =
        if counts.validation == 0 or counts.test == 0,
          do: "Add validation and test data before verification."

      %{
        local_score:
          study.recipe == "saved_responses" && Tune.UI.Recipes.SavedResponses.local?(study),
        splits: Runner.available_splits(study),
        counts: counts,
        evaluate: run_setup(study, :evaluate),
        tune: if(!replay?(study), do: run_setup(study, :tune)),
        comparison: comparison_setup(Runner.latest_search(study.id), study),
        tune_issue: issue,
        verify_issue: issue || missing
      }
    end

    defp tune_issue(%{recipe: "routing"}, %{validation: 0}),
      do: "Add validation data for candidate search."

    defp tune_issue(%{recipe: "structured_prompt"}, %{train: 0}),
      do: "Add training data before tuning."

    defp tune_issue(%{recipe: "structured_prompt", config: %{"strategy" => s}}, %{validation: 0})
         when s not in @training_only_strategies, do: "Add validation data for candidate search."

    defp tune_issue(_, _), do: nil
  end
end
