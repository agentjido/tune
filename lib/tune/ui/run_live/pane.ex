if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.RunLive.Pane do
    @moduledoc false
    use Phoenix.Component
    alias Tune.UI.Inspection

    attr(:id, :string, required: true)
    attr(:side, :map, required: true)
    attr(:observation, :any, required: true)
    attr(:recipe, :string, required: true)
    attr(:tab, :string, required: true)

    @spec side(map()) :: Phoenix.LiveView.Rendered.t()
    def side(assigns) do
      verdict = Inspection.verdict(assigns.observation, assigns.recipe)
      assigns = assign(assigns, :verdict, verdict)

      ~H"""
      <section id={@id} class="min-w-0 wrap-anywhere">
        <header class="flex flex-wrap items-start justify-between gap-2 border-b border-gray-700 px-5 py-4 md:px-7">
          <div>
            <h2 class="text-xl font-bold">{@side.label}</h2>
            <p class="mt-1 text-sm tabular-nums text-gray-300">{@side.summary}</p>
          </div>
          <span class={["font-mono font-semibold", verdict_color(@verdict)]}>{label(@verdict)}</span>
        </header>
        <div class="space-y-5 px-5 py-4 md:px-7">
          <p :if={!@observation} class="text-amber-200">No matching observation for this trial.</p>
          <.details :if={@observation} row={@observation} tab={@tab} agent={@recipe == "agent_traces"} />
        </div>
      </section>
      """
    end

    defp details(assigns) do
      ~H"""
      <%= if @tab == "raw" do %>
        <pre class="whitespace-pre-wrap font-mono text-sm text-gray-200">{raw(@row, @agent)}</pre>
      <% else %>
        <p :if={@row.error} class="text-rose-300">{Tune.UI.Components.error_message(@row.error)}</p>
        <%= if @tab == "trace" do %>
          <div>
            <h3 class="mb-3 text-xs font-semibold tracking-widest text-gray-400 uppercase">Answer</h3>
            <pre class="whitespace-pre-wrap font-mono text-base">{text(answer(@row.output))}</pre>
          </div>
          <div :if={@agent}>
            <h3 class="mb-3 text-xs font-semibold tracking-widest text-gray-400 uppercase">Tool calls</h3>
            <.tools row={@row} />
          </div>
          <div :if={!@agent}>
            <h3 class="mb-3 text-xs font-semibold tracking-widest text-gray-400 uppercase">Expected</h3>
            <pre class="whitespace-pre-wrap text-sm">{text(@row.metadata.case.expected)}</pre>
          </div>
        <% else %>
          <div>
            <h3 class="mb-3 text-xs font-semibold tracking-widest text-gray-400 uppercase">Reference</h3>
            <pre class="whitespace-pre-wrap text-sm">{text(@row.metadata.case.expected)}</pre>
          </div>
        <% end %>
        <div>
          <h3 class="mb-3 text-xs font-semibold tracking-widest text-gray-400 uppercase">Checks</h3>
          <ul class="space-y-2.5 font-mono text-sm md:text-base">
            <li :for={{key, value} <- checks(@row, @agent, @tab)} class={if @agent, do: check_color(value), else: "text-gray-200"}>
              {check_label(key, value)}
            </li>
            <li :for={{name, error} <- @row.score_errors} class="text-sm text-amber-200">! {name} · {Tune.UI.Components.error_message(error)}</li>
          </ul>
        </div>
        <div :if={@tab == "checks" && map_size(@row.scores) > 0}>
          <h3 class="mb-2 text-xs font-semibold tracking-widest text-gray-400 uppercase">Scores</h3>
          <dl class="divide-y divide-gray-800 font-mono text-sm">
            <div :for={{key, value} <- Enum.sort(@row.scores)} class="flex justify-between gap-4 py-2">
              <dt>{key}</dt><dd>{value}</dd>
            </div>
          </dl>
        </div>
      <% end %>
      """
    end

    defp tools(assigns) do
      calls = Tune.AgentTrace.calls(assigns.row.metadata.case, assigns.row.output)
      assigns = assign(assigns, :calls, calls)

      ~H"""
      <div class="min-h-15 space-y-2 font-mono text-sm">
        <%= case @calls do %>
          <% {:ok, []} -> %>
            <p class={["rounded px-3 py-2", if(@row.scores[:tools] == 1, do: "bg-white/5", else: "bg-rose-400/10")]}>No tool calls</p>
          <% {:ok, entries} -> %>
            <div :for={call <- entries} class={["rounded px-3 py-2", if(call[:status] in ["ok", "completed", "success"], do: "bg-emerald-400/10", else: "bg-amber-300/10")]}>
              <p>{call.name}</p>
              <p class="mt-1 text-gray-300">↳ {call[:status] || "No recorded outcome"}</p>
            </div>
          <% {:error, _} -> %>
            <p class="rounded bg-amber-300/10 px-3 py-2 text-amber-200">Tool evidence unavailable</p>
        <% end %>
      </div>
      """
    end

    defp checks(row, true, tab) do
      base = [{"Correct answer", row.scores[:answer]}]

      case Tune.Scores.ToolUseCorrectness.score(
             %Tune.Scores.ToolUseCorrectness{},
             row.metadata.case,
             row.output
           ) do
        %{details: %{checks: policy}} ->
          base ++ policy_checks(row, policy, tab)

        _ ->
          base
      end
    end

    defp checks(row, _, _), do: Enum.sort(row.scores)

    defp policy_checks(row, policy, tab) do
      rules = row.metadata.case.expected
      full? = tab == "checks"
      needs_tools = rules.required_tools != []

      name =
        if rules.required_tools == ["lookup"],
          do: "Required lookup",
          else: "Required tools completed"

      for {label, value, true} <- [
            {"Required tools attempted", policy.required_tools, full? and needs_tools},
            {name, row.scores[:success], needs_tools},
            {"No forbidden tools", policy.forbidden_tools,
             rules.forbidden_tools != [] and
               (full? or not needs_tools or not policy.forbidden_tools)},
            {"Tool order", policy.tool_order, rules.tool_order != []},
            {"Within budget", policy.max_tool_calls, rules[:max_tool_calls] != nil},
            {"Completed", row.output.status == "completed",
             full? or row.output.status != "completed"}
          ],
          do: {label, value}
    end

    defp check_label(key, value) when is_binary(key) and value in [true, 1, 1.0], do: "✓ #{key}"
    defp check_label(key, value) when is_binary(key) and not is_nil(value), do: "× #{key}"
    defp check_label(key, nil), do: "? #{key}"
    defp check_label(key, value), do: "#{key}  #{value}"
    defp check_color(nil), do: "text-amber-200"
    defp check_color(value) when value == 1 or value == true, do: "text-emerald-300"
    defp check_color(_), do: "text-rose-300"

    defp verdict_color(:pass), do: "text-emerald-300"
    defp verdict_color(:fail), do: "text-rose-300"
    defp verdict_color(:scored), do: "text-gray-300"
    defp verdict_color(_), do: "text-amber-200"

    defp label(:pass), do: "✓ Pass"
    defp label(:fail), do: "× Fail"
    defp label(status), do: status |> to_string() |> String.capitalize()

    defp answer(%{response: response}), do: response
    defp answer(%{"response" => response}), do: response
    defp answer(value), do: value

    defp raw(row, agent?) do
      values = Map.take(row, [:id, :status, :output, :scores])
      record = Map.merge(values, Map.take(row.metadata.case, [:input, :expected]))

      if agent? do
        metadata =
          Map.take(row.metadata.case.metadata, [
            :trial,
            :group,
            :format_version,
            :definition_version,
            :evidence_complete
          ])

        text(Map.put(record, :metadata, metadata))
      else
        text(record)
      end
    end

    defp text(value) when is_binary(value), do: value

    defp text(value) do
      Tune.JSON.pretty_encode!(value)
    rescue
      _ -> inspect(value, pretty: true, limit: 100, printable_limit: 4_000)
    end
  end
end
