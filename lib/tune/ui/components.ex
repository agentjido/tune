if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.Components do
    @moduledoc false
    use Phoenix.Component

    @pages [
      {"dashboard", "Home", "/"},
      {"studies", "Studies", "/studies"},
      {"datasets", "Datasets", "/datasets"},
      {"runs", "Experiments", "/runs"},
      {"artifacts", "Artifacts", "/artifacts"},
      {"settings", "Settings", "/settings"}
    ]

    attr(:title, :string, required: true)
    attr(:active, :string, default: nil)
    attr(:compact, :boolean, default: false)
    attr(:crumbs, :list, default: [])
    attr(:subtitle, :string, default: nil)
    slot(:action)
    slot(:inner_block, required: true)

    @spec shell(map()) :: Phoenix.LiveView.Rendered.t()
    def shell(assigns) do
      assigns = assign(assigns, :pages, @pages)

      ~H"""
      <div class={["flex min-h-dvh min-w-0 flex-col bg-[#12151b] font-sans text-gray-100 selection:bg-emerald-300/25", @compact && "sm:h-dvh"]}>
        <a href="#workspace" class="sr-only focus:not-sr-only focus:p-2">Skip to content</a>
        <header class="flex h-16 shrink-0 items-center gap-3 border-b border-gray-700 px-4 md:gap-5 md:px-6">
          <a href="/" aria-label="Tune home" class="inline-flex shrink-0 items-center gap-2 text-xl font-bold tracking-tight md:text-2xl">
            <span aria-hidden="true" class="font-mono font-bold text-emerald-300">&gt;_</span>Tune
          </a>
          <span aria-hidden="true" class="h-6 w-px shrink-0 bg-gray-600"></span>
          <nav aria-label="Main navigation" class="flex min-w-0 flex-1 items-center">
            <div :if={@crumbs == []} class="hidden items-center gap-6 lg:flex">
              <a :for={{id, label, path} <- @pages} href={path}
                class={["py-2 text-sm font-medium hover:text-emerald-200", if(id == @active, do: "text-emerald-300", else: "text-gray-300")]}
                aria-current={if(id == @active, do: "page")}>{label}</a>
            </div>
            <div :if={@crumbs != []} class="hidden min-w-0 items-center gap-3 text-sm sm:flex lg:gap-4 lg:text-base">
              <span :for={{name, path} <- @crumbs} class="flex min-w-0 items-center gap-3 lg:gap-4">
                <a class="truncate text-gray-300 hover:text-emerald-300" href={path}>{name}</a>
                <span aria-hidden="true" class="text-gray-500">/</span>
              </span>
              <span class="shrink-0 text-gray-100" aria-current="page">{@title}</span>
            </div>
            <details class={["dropdown z-30 shrink-0", if(@crumbs == [], do: "lg:hidden", else: "sm:ml-2")]}>
              <summary aria-label="Open navigation" class="btn btn-ghost btn-sm px-2 text-gray-300">
                <span class={@crumbs != [] && "sm:hidden"}>Menu</span>
                <span aria-hidden="true">⌄</span>
              </summary>
              <ul class="menu dropdown-content mt-2 w-48 max-w-[calc(100vw-8.5rem)] rounded-lg border border-gray-700 bg-gray-900 p-2 shadow-xl">
                <li :for={{id, label, path} <- @pages}>
                  <a href={path} class={@active == id && "text-emerald-300"}>{label}</a>
                </li>
                <li :for={{name, path} <- @crumbs} class="sm:hidden"><a href={path}>{name}</a></li>
              </ul>
            </details>
          </nav>
          <span class="hidden shrink-0 items-center gap-2 font-mono text-sm text-gray-300 sm:flex" title="Local session. Data stays in memory until Tune stops.">
            <span class="size-2 rounded-full bg-emerald-300"></span>Local
          </span>
          {render_slot(@action)}
        </header>
        <main id="workspace" tabindex="-1" class={if @compact, do: "min-h-0 flex-1", else: "mx-auto w-full min-w-0 max-w-7xl flex-1 px-4 py-6 sm:px-8 sm:py-9 lg:px-12"}>
          <header :if={!@compact} class="mb-6">
            <h1 class="text-2xl font-bold tracking-tight wrap-anywhere sm:text-3xl">{@title}</h1>
            <p :if={@subtitle} class="mt-1.5 text-sm text-gray-400">{@subtitle}</p>
          </header>
          {render_slot(@inner_block)}
        </main>
        <footer :if={!@compact} class="border-t border-gray-800 px-6 py-3 text-center text-xs text-gray-400">
          Local session · Studies, runs and artifacts stay in memory until Tune stops.
        </footer>
      </div>
      """
    end

    attr(:href, :string, default: nil)
    attr(:rest, :global, include: ~w(type disabled form name value))
    slot(:inner_block, required: true)

    @spec action(map()) :: Phoenix.LiveView.Rendered.t()
    def action(assigns) do
      assigns =
        assign(
          assigns,
          :style,
          "btn btn-sm h-9 shrink-0 rounded-md border-0 bg-emerald-300 px-4 text-sm font-semibold text-gray-950 shadow-none hover:bg-emerald-200 disabled:bg-gray-800 disabled:text-gray-400"
        )

      ~H"""
      <a :if={@href} href={@href} class={@style} {@rest}>{render_slot(@inner_block)}</a>
      <button :if={!@href} class={@style} {@rest}>{render_slot(@inner_block)}</button>
      """
    end

    attr(:study, :map, required: true)
    attr(:current, :atom, required: true)
    slot(:inner_block, required: true)

    @spec study_shell(map()) :: Phoenix.LiveView.Rendered.t()
    def study_shell(assigns) do
      ~H"""
      <.shell title={@study.name} active="studies" subtitle={recipe_label(@study.recipe) <> " · " <> @study.id}>
        <:action>
          <.action :if={@current != :run} href={"/studies/#{@study.id}/run"}>Run setup</.action>
          <a :if={@current == :run} href="/runs" class="btn btn-sm">All experiments</a>
        </:action>
        <.study_steps study={@study} current={@current}/>
        {render_slot(@inner_block)}
      </.shell>
      """
    end

    attr(:study, :map, required: true)
    attr(:current, :atom, required: true)

    @spec study_steps(map()) :: Phoenix.LiveView.Rendered.t()
    def study_steps(assigns) do
      links = [
        {:overview, "Overview", ""},
        {:settings, "Target", "/settings"},
        {:data, "Cases", "/data"},
        {:metrics, "Metrics", "/metrics"},
        {:preview, "Playground", "/preview"},
        {:run, "Runs", "/run"},
        {:optimize, "Optimize", "/optimize"},
        {:verify, "Verify", "/verify"}
      ]

      links = if replay?(assigns.study), do: Enum.take(links, 6), else: links
      assigns = assign(assigns, :links, links)

      ~H"""
      <nav aria-label="Study navigation" class="mb-6 flex flex-wrap gap-x-5 border-b border-gray-700">
        <a :for={{page, label, suffix} <- @links}
          class={["border-b-2 px-1 py-3 text-sm font-medium hover:text-emerald-200", if(@current == page, do: "border-emerald-300 text-emerald-300", else: "border-transparent text-gray-300")]}
          aria-current={if(@current == page, do: "page")}
          href={"/studies/#{@study.id}#{suffix}"}
        >{label}</a>
      </nav>
      """
    end

    @doc "Checks whether the recipe evaluates saved responses or agent traces."
    @spec replay?(map()) :: boolean()
    def replay?(study), do: study.recipe in ["saved_responses", "agent_traces"]

    @doc "Returns the registered recipe label or its ID if unavailable."
    @spec recipe_label(String.t()) :: String.t()
    def recipe_label(id) do
      case Tune.UI.Registry.fetch(id) do
        {:ok, module} -> module.label()
        _ -> id
      end
    end

    @doc "Collects the models, scores and limits shown before a run."
    @spec run_setup(map(), atom()) :: map()
    def run_setup(study, mode) do
      with {:ok, recipe} <- Tune.UI.Registry.fetch(study.recipe),
           {:ok, pipeline} <- recipe.build(study) do
        %{
          models: Tune.UI.Evidence.model_configs(pipeline),
          scores: Enum.map(pipeline.scores, & &1.name),
          limit: Map.get(pipeline.limits, :model_calls),
          splits:
            if(mode == :tune, do: Tune.UI.Runner.run_splits(pipeline, :tune, nil), else: []),
          error: nil
        }
      else
        {:error, error} -> %{error: error}
      end
    end

    attr(:setup, :map, required: true)
    attr(:counts, :map, default: %{})

    @spec setup_details(map()) :: Phoenix.LiveView.Rendered.t()
    def setup_details(assigns) do
      ~H"""
      <p :if={@setup.error} class="text-sm" role="alert">{error_message(@setup.error)}</p>
      <dl :if={!@setup.error} class="grid gap-3 text-sm sm:grid-cols-3">
        <div :if={map_size(@setup.models) > 0} class="min-w-0">
          <dt class="font-semibold">Models</dt>
          <dd :for={{role, model} <- Enum.sort(@setup.models)} class="break-all">{role} · {model["model"]}</dd>
        </div>
        <div>
          <dt class="font-semibold">Metrics</dt>
          <dd>{Enum.join(@setup.scores, ", ")}</dd>
        </div>
        <div :if={map_size(@setup.models) > 0}>
          <dt class="font-semibold">Model-call limit</dt>
          <dd>{@setup.limit || "Not set"}</dd>
        </div>
        <div :if={@setup.splits != []} class="sm:col-span-3">
          <dt class="font-semibold">Search data</dt>
          <dd :for={split <- @setup.splits}>{split} · {Map.get(@counts, split, 0)} rows</dd>
        </div>
      </dl>
      """
    end

    @doc "Describes the source run and settings for a comparison."
    @spec comparison_setup(map() | nil, map()) :: map() | nil
    def comparison_setup(nil, _study), do: nil

    def comparison_setup(source, study) do
      %{
        source_id: source.id,
        partial_reason: Tune.UI.Run.partial_reason(source),
        setup: run_setup(%{source.study_snapshot | data: study.data}, :compare),
        splits: Tune.UI.Runner.available_splits(study),
        counts: Map.new(study.data, fn {split, rows} -> {split, length(rows)} end)
      }
    end

    attr(:comparison, :map, required: true)

    @spec compare_form(map()) :: Phoenix.LiveView.Rendered.t()
    def compare_form(assigns) do
      ~H"""
      <section class="card mb-6 rounded-lg border border-gray-700 bg-white/[0.02]">
        <div class="card-body">
          <h2 class="card-title">Compare with baseline</h2>
          <p class="text-sm">Search run <a class="link" href={"/runs/#{@comparison.source_id}"}>{@comparison.source_id}</a></p>
          <p :if={@comparison.partial_reason} class="alert alert-warning">Partial search · {@comparison.partial_reason}. Compare the best available result.</p>
          <.setup_details setup={@comparison.setup} />
          <p :if={:test not in @comparison.splits}>No test rows. Add test data or choose another available split.</p>
          <form phx-submit="compare" class="flex flex-wrap items-end gap-3">
            <label for="comparison-split" class="form-control">
              <span class="label-text mb-1">Dataset split</span>
              <select id="comparison-split" name="split" class="select select-bordered" required disabled={@comparison.splits == [] || @comparison.setup.error != nil}>
                <option value="" selected>Choose a split</option>
                <option :for={split <- @comparison.splits} value={split}>{split} · {@comparison.counts[split]} rows</option>
              </select>
            </label>
            <.action type="submit" disabled={@comparison.splits == [] || @comparison.setup.error != nil} phx-disable-with="Starting…">Compare with baseline</.action>
          </form>
        </div>
      </section>
      """
    end

    attr(:artifact, :map, required: true)
    attr(:id, :string, required: true)

    @spec learned_values(map()) :: Phoenix.LiveView.Rendered.t()
    def learned_values(assigns) do
      ~H"""
      <div id={@id} class="mt-2 flex min-w-0 flex-wrap gap-x-5 gap-y-2 font-mono text-sm wrap-anywhere">
        <div :for={{key, value} <- Enum.sort(@artifact.parameters)} class="min-w-0">
          <span class="text-gray-400">{key}</span>
          <span :if={is_number(value) || is_boolean(value)} class="ml-1 text-emerald-300">{to_string(value)}</span>
          <details :if={!is_number(value) && !is_boolean(value)} class="mt-1">
            <summary class="cursor-pointer text-emerald-300">Show value</summary>
            <pre class="mt-1 max-h-60 overflow-auto whitespace-pre-wrap">{Tune.JSON.pretty_encode!(value)}</pre>
          </details>
        </div>
      </div>
      """
    end

    attr(:id, :string, required: true)
    attr(:labels, :list, required: true)
    attr(:values, :list, required: true)

    @spec chart(map()) :: Phoenix.LiveView.Rendered.t()
    def chart(assigns) do
      {min, max} = Enum.min_max([0 | assigns.values])

      assigns =
        assign(assigns,
          entries: Enum.zip(assigns.labels, assigns.values),
          min: min,
          max: if(min == max, do: 1, else: max)
        )

      ~H"""
      <dl id={@id} class="mt-3 space-y-3">
        <div :for={{label, value} <- @entries}>
          <dt class="text-sm">{label}</dt>
          <dd class="flex items-center gap-3">
            <meter aria-hidden="true" min={@min} max={@max} value={value} class="w-full"></meter>
            <span class="text-sm tabular-nums">{if is_float(value), do: Float.round(value, 4), else: value}</span>
          </dd>
        </div>
      </dl>
      """
    end

    @doc "Formats an exception or other failure for display."
    @spec error_message(term()) :: String.t()
    def error_message(error) when is_exception(error), do: Exception.message(error)
    def error_message(error), do: inspect(error, pretty: true, limit: 20)

    @doc "Lists model names available for selection in the workbench."
    @spec known_models() :: [String.t()]
    def known_models do
      study_models =
        Tune.UI.Store.list_studies()
        |> Enum.map(& &1.config["model"])
        |> Enum.filter(&is_binary/1)
        |> Enum.reject(&(&1 == ""))

      Enum.uniq(available_models() ++ study_models)
    end

    @doc "Lists configured ReqLLM models one provider at a time, which avoids a full catalog scan."
    @spec available_models(keyword(), [atom()]) :: [String.t()]
    def available_models(opts \\ [], providers \\ ReqLLM.Providers.list()) do
      Enum.flat_map(providers, &ReqLLM.available_models([scope: &1] ++ opts))
    end
  end
end
