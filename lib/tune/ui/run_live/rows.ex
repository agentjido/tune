if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.RunLive.Rows do
    @moduledoc false
    use Phoenix.Component

    import Tune.UI.Components, only: [error_message: 1]

    alias Tune.UI.Inspection

    @size 10

    attr(:rows, :list, required: true)
    attr(:recipe, :string, required: true)
    attr(:page, :integer, required: true)
    attr(:query, :string, required: true)
    attr(:outcome, :string, required: true)
    attr(:expanded, :any, required: true)

    @spec results(map()) :: Phoenix.LiveView.Rendered.t()
    def results(assigns) do
      needle = String.downcase(String.trim(assigns.query))

      matches =
        Enum.filter(assigns.rows, fn row ->
          (assigns.outcome == "" or
             to_string(Inspection.verdict(row, assigns.recipe)) == assigns.outcome) and
            String.contains?(String.downcase(row.id), needle)
        end)

      count = length(matches)
      offset = min(assigns.page, div(max(0, count - 1), @size)) * @size

      assigns =
        assign(assigns,
          count: count,
          offset: offset,
          last: min(offset + @size, count),
          shown: Enum.slice(matches, offset, @size),
          outcomes:
            Enum.map(assigns.rows, &Inspection.verdict(&1, assigns.recipe))
            |> Enum.uniq()
            |> Enum.sort(),
          summary: Inspection.summary_from(assigns.rows, assigns.recipe)
        )

      ~H"""
      <section id="row-results" class="min-w-0 space-y-3">
        <div class="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h3 class="font-semibold">Row results</h3>
            <p class="mt-1 text-sm text-gray-400">{@summary}</p>
          </div>
          <form id="row-filter" class="flex flex-wrap items-center gap-2" phx-change="filter-rows" phx-submit="filter-rows">
            <input class="input input-sm min-w-28 flex-1" type="search" name="query" placeholder="Find a row…" aria-label="Find a row" value={@query} phx-debounce="120"/>
            <select class="select select-sm w-auto" name="outcome" aria-label="Row outcome">
              <option value="">All outcomes</option>
              <option :for={outcome <- @outcomes} selected={@outcome == to_string(outcome)} value={outcome}>{label(outcome)}</option>
            </select>
          </form>
        </div>
        <p :if={@count == 0} role="status" class="py-4 text-sm text-gray-400">No rows match these filters.</p>
        <div :if={@count > 0} class="overflow-x-auto">
          <table class="table table-sm">
            <thead><tr><th>Row</th><th>Outcome</th><th class="hidden sm:table-cell">Score</th><th class="hidden md:table-cell">Expected</th><th class="hidden md:table-cell">Output</th><th></th></tr></thead>
            <tbody>
              <%= for {row, n} <- Enum.with_index(@shown, @offset) do %>
                <% verdict = Inspection.verdict(row, @recipe) %>
                <tr class="hover:bg-white/[0.03]">
                  <td class="max-w-28 font-mono wrap-anywhere sm:max-w-44 sm:truncate" title={row.id}>{row.id}</td>
                  <td class={tone(verdict)}>{outcome(row, verdict)}</td>
                  <td class="hidden font-mono sm:table-cell">{score(row)}</td>
                  <td class="hidden max-w-40 truncate font-mono md:table-cell">{compact(row.metadata.case.expected)}</td>
                  <td class="hidden max-w-40 truncate font-mono md:table-cell">{compact(row.output)}</td>
                  <td class="text-right">
                    <button type="button" phx-click="row-detail" phx-value-row={n} aria-controls={"detail-#{n}"}
                      aria-expanded={to_string(@expanded == n)} aria-label={"Row #{row.id} details"} class="btn btn-sm btn-ghost whitespace-nowrap px-1.5 text-emerald-300 sm:px-3">
                      {if @expanded == n, do: "Close", else: "Details"}<span class="hidden sm:inline" aria-hidden="true">{if @expanded == n, do: "↑", else: "↓"}</span>
                    </button>
                  </td>
                </tr>
                <tr id={"detail-#{n}"} class={@expanded != n && "hidden"}>
                  <td colspan="6" class="bg-black/10 p-4">
                    <.evidence row={row} />
                  </td>
                </tr>
              <% end %>
            </tbody>
          </table>
        </div>
        <div :if={@count > 0} class="flex flex-wrap items-center justify-between gap-2 text-sm">
          <span role="status" class="font-mono text-gray-400">{@offset + 1}–{@last} of {@count}</span>
          <div :if={@offset > 0 || @last < @count} class="flex items-center gap-2">
            <button class="btn btn-sm" id="previous-rows" disabled={@offset == 0} phx-click="row-page" phx-value-direction="back">Previous</button>
            <button class="btn btn-sm" id="next-rows" disabled={@last == @count} phx-click="row-page" phx-value-direction="next">Next</button>
          </div>
        </div>
      </section>
      """
    end

    defp evidence(assigns) do
      row = assigns.row
      errors = Enum.reject([row.error | Map.values(row.score_errors)], &is_nil/1)
      assigns = assign(assigns, responses: response_texts(row.prediction), errors: errors)

      ~H"""
      <dl class="grid gap-4 text-sm wrap-anywhere lg:grid-cols-2">
        <div class="lg:col-span-2"><dt class="font-semibold">Row ID</dt><dd class="font-mono">{@row.id}</dd></div>
        <div :for={{label, value} <- [{"Input", @row.metadata.case.input}, {"Expected", @row.metadata.case.expected}, {"Full output", @row.output}, {"Scores", @row.scores}]} class="min-w-0">
          <dt class="mb-1 font-semibold">{label}</dt>
          <dd><pre class="max-h-64 overflow-auto whitespace-pre-wrap">{inspect(value, pretty: true, limit: :infinity, printable_limit: :infinity)}</pre></dd>
        </div>
        <div :if={@responses != []}>
          <dt class="font-semibold">Model responses</dt>
          <dd :for={text <- @responses} class="whitespace-pre-wrap">{text}</dd>
        </div>
        <div :if={@errors != []}>
          <dt class="font-semibold">Errors</dt>
          <dd :for={error <- @errors} class="whitespace-pre-wrap text-amber-200">{error_message(error)}</dd>
        </div>
      </dl>
      """
    end

    defp response_texts(nil), do: []

    defp response_texts(prediction) do
      for %{response: %ReqLLM.Response{} = response} <- prediction.steps,
          text = ReqLLM.Response.text(response),
          text not in [nil, ""],
          do: text
    end

    defp compact(%{response: text}), do: compact(text)
    defp compact(%{"response" => text}), do: compact(text)
    defp compact(%{reference: text}), do: compact(text)
    defp compact(%{"reference" => text}), do: compact(text)

    defp compact(value) when is_map(value) and map_size(value) == 1,
      do: compact(value |> Map.values() |> hd())

    defp compact(text) when is_binary(text), do: String.slice(text, 0, 80)
    defp compact(value), do: inspect(value, limit: 3, printable_limit: 80)

    defp outcome(%{scores: %{exact_match: _}}, :pass), do: "Match"
    defp outcome(%{scores: %{exact_match: score}}, :fail) when score == 0, do: "Mismatch"
    defp outcome(_, verdict), do: label(verdict)

    defp label(outcome), do: outcome |> to_string() |> String.capitalize()
    defp tone(:pass), do: "text-emerald-300"
    defp tone(:fail), do: "text-rose-300"
    defp tone(:scored), do: "text-gray-300"
    defp tone(_), do: "text-amber-200"

    defp score(%{metadata: %{selected_score: value}}) when is_float(value),
      do: Float.round(value, 4)

    defp score(%{metadata: %{selected_score: value}}), do: value
    defp score(_), do: "—"
  end
end
