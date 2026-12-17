if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.StudyLive.Data do
    @moduledoc false
    use Tune.UI.Web, :live_view

    @impl true
    def mount(%{"id" => id}, _session, socket) do
      case Tune.UI.Store.get_study(id) do
        nil ->
          {:ok, push_navigate(socket, to: "/studies")}

        study ->
          {:ok, assign_data(socket, study, nil)}
      end
    end

    @impl true
    def handle_event("save", %{"data" => params}, socket) do
      with {:ok, data} <- decode_splits(params),
           {:ok, study} <- Tune.UI.Store.update_study(socket.assigns.study.id, %{data: data}) do
        {:noreply, assign_data(socket, study, "Data saved.")}
      else
        {:error, split, message} ->
          {:noreply, save_error(socket, params, split, message)}

        {:error, error} ->
          message = error_message(error)

          split =
            Enum.find([:test, :train, :validation], &String.starts_with?(message, "#{&1} row "))

          {:noreply, save_error(socket, params, split, message)}
      end
    end

    def handle_event("preview-page", %{"page" => page}, socket) do
      index = if page == "next", do: socket.assigns.page + 1, else: socket.assigns.page - 1
      {:noreply, paginate(socket, index)}
    end

    defp decode_splits(params) do
      Enum.reduce_while([:test, :train, :validation], {:ok, %{}}, fn split, {:ok, data} ->
        case decode(params[to_string(split)] || "[]") do
          {:ok, rows} when is_list(rows) ->
            add_split(data, split, rows)

          {:ok, _value} ->
            {:halt, {:error, split, "Use a JSON array of rows."}}

          {:error, message} ->
            {:halt, {:error, split, message}}
        end
      end)
    end

    defp add_split(data, split, rows) do
      if Enum.count_until(rows, 1_001) > 1_000,
        do: {:halt, {:error, split, "Use at most 1,000 rows."}},
        else: {:cont, {:ok, Map.put(data, split, rows)}}
    end

    defp decode(text) do
      case JSON.decode(text) do
        {:ok, row} when is_map(row) ->
          {:ok, [row]}

        {:ok, value} ->
          {:ok, value}

        {:error, _} ->
          if String.starts_with?(String.trim_leading(text), "{"),
            do: decode_lines(text),
            else: {:error, "This JSON is invalid. Check the brackets, quotes and commas."}
      end
    end

    defp decode_lines(text) do
      text
      |> String.splitter("\n")
      |> Stream.with_index(1)
      |> Stream.reject(fn {line, _} -> String.trim(line) == "" end)
      |> Stream.take(1_001)
      |> Enum.reduce_while({:ok, []}, fn {line, n}, {:ok, acc} ->
        case JSON.decode(line) do
          {:ok, row} when is_map(row) -> {:cont, {:ok, [row | acc]}}
          _ -> {:halt, {:error, "Invalid JSON object on line #{n}."}}
        end
      end)
      |> case do
        {:ok, rows} -> {:ok, Enum.reverse(rows)}
        error -> error
      end
    end

    defp save_error(socket, params, split, message) do
      assign(socket,
        error: message,
        error_split: split,
        notice: nil,
        form: to_form(params, as: :data)
      )
    end

    @impl true
    def render(assigns) do
      ~H"""
      <.study_shell study={@study} current={:data}>
        <div class="grid items-start gap-7 lg:grid-cols-[minmax(0,1.5fr)_minmax(0,1fr)]">
          <form id="cases-editor" phx-submit="save" class="min-w-0 space-y-4">
            <h2 class="text-lg font-semibold">Edit cases</h2>
            <div class="space-y-1 text-sm leading-6 text-gray-300">
              <p :if={@study.recipe == "saved_responses"}>Include <code>input</code> and <code>output</code>. Reference scores need <code>expected</code>. Retrieval judges need <code>user_input</code> and <code>retrieved_contexts</code> inside <code>input</code>.</p>
              <p :if={@study.recipe == "structured_prompt"}>Use <code>inputs</code> and <code>labels</code> with the field names in Target.</p>
              <p :if={@study.recipe == "agent_traces"}>Paste redacted Tune agent traces. Each case ID and trial must be unique. Tune removes tool arguments when it saves the data.</p>
              <p :if={@study.recipe == "routing"}>Use a unique ID, risk from 0 to 100 and the expected label <code>standard</code> or <code>review</code>.</p>
              <p class="text-gray-400">Use a JSON array or one JSON object per line. Each split accepts up to 1,000 rows.</p>
            </div>
            <p :if={@error && !@error_split} class="text-rose-300" role="alert">{@error}</p>
            <details :if={@example} class="text-sm">
              <summary class="cursor-pointer text-emerald-300">JSON example</summary>
              <pre class="mt-2 max-h-72 overflow-auto rounded-md bg-black/20 p-4"><code>{@example}</code></pre>
            </details>
            <details :for={{split, label} <- @splits} class="rounded-lg border border-gray-700 bg-white/[0.02]" open={@opened == split || @error_split == split}>
              <summary class="cursor-pointer p-4 font-medium">{label} · {@counts[split]}</summary>
              <div class="px-4 pb-4">
                <p :if={@error_split == split} id={"data-#{split}-error"} role="alert" class="mb-2 text-sm text-rose-300">{@error}</p>
                <textarea id={"data-#{split}"} aria-label={label} aria-invalid={if(@error_split == split, do: "true")}
                  aria-describedby={if(@error_split == split, do: "data-#{split}-error")}
                  class="textarea min-h-52 w-full bg-black/20 font-mono text-sm" spellcheck="false"
                  name={@form[split].name}>{@form[split].value}</textarea>
              </div>
            </details>
            <div class="flex flex-wrap items-center gap-3">
              <.action type="submit" phx-disable-with="Saving…">Save data</.action>
              <p role="status" class="text-sm text-emerald-300">{@notice}</p>
              <a class="text-sm text-gray-300 hover:text-emerald-300" href={"/studies/#{@study.id}/preview"}>Open playground →</a>
            </div>
          </form>
          <section class="min-w-0">
            <div class="flex items-center justify-between gap-2 border-b border-gray-700 pb-3">
              <h2 class="font-semibold">Saved cases</h2><span class="font-mono text-sm text-gray-400">{length(@rows)}</span>
            </div>
            <p :if={@rows == []} class="py-5 text-sm text-gray-400">Save rows to inspect the parsed cases here.</p>
            <details :for={row <- @preview} class="border-b border-gray-800 py-3 text-sm">
              <summary class="cursor-pointer truncate"><span class="mr-3 font-mono text-emerald-300">{row.role}</span> {row.id} · {inspect(row.inputs, limit: 3, printable_limit: 80)}</summary>
              <pre class="mt-3 max-h-72 overflow-y-auto whitespace-pre-wrap wrap-anywhere text-xs text-gray-300">{row.body}</pre>
            </details>
            <div :if={length(@rows) > 8} class="mt-3 flex items-center justify-between text-xs">
              <button class="btn btn-ghost btn-sm" phx-click="preview-page" phx-value-page="prev" disabled={@page == 0}>← Back</button>
              <span>Page {@page + 1} of {ceil(length(@rows) / 8)}</span>
              <button class="btn btn-ghost btn-sm" phx-click="preview-page" phx-value-page="next" disabled={(@page + 1) * 8 >= length(@rows)}>Next →</button>
            </div>
          </section>
        </div>
      </.study_shell>
      """
    end

    defp encode(rows) do
      rows
      |> Enum.map(fn
        %Tune.Replay{} = row -> Tune.Replay.to_map(row)
        row -> row
      end)
      |> Tune.JSON.pretty_encode!()
    end

    defp preview_row({role, row, n}) do
      saved = if is_struct(row, Tune.Replay), do: Tune.Replay.to_map(row), else: row
      {id, inputs} = preview_fields(saved, n)
      %{role: role, id: id, inputs: inputs, body: Tune.JSON.pretty_encode!(saved)}
    end

    defp preview_fields(saved, n) when is_map(saved) do
      inputs = Tune.Case.field(saved, :inputs, Tune.Case.field(saved, :input, saved))
      id = Tune.Case.field(saved, :id) || n
      trial = get_in(saved, [:metadata, :trial])

      case Tune.Case.normalize_id(id) do
        {:ok, id} when is_integer(trial) -> {"#{id} · Trial #{trial}", inputs}
        {:ok, id} -> {id, inputs}
        :error -> {"Invalid ID on row #{n + 1}", inputs}
      end
    end

    defp preview_fields(value, n) do
      {n, value}
    end

    defp example(%{recipe: "routing"}),
      do: Tune.JSON.pretty_encode!([%{id: "ticket-1", input: 65, expected: "review"}])

    defp example(%{recipe: "agent_traces"}),
      do: Tune.UI.Examples.Support.traces("GEPA") |> Enum.take(1) |> Tune.JSON.pretty_encode!()

    defp example(%{recipe: "saved_responses", config: %{"metric" => m}})
         when m in ["normalized_match", "token_f1"],
         do:
           Tune.JSON.pretty_encode!([
             %{input: "Capital of France?", expected: "Paris", output: "Paris!"}
           ])

    defp example(%{recipe: "structured_prompt", config: config}) do
      output =
        case config["output_type"] do
          "integer" -> 1
          "float" -> 1.0
          "boolean" -> true
          _ -> "Example answer"
        end

      Tune.JSON.pretty_encode!([
        %{
          inputs: %{config["input_name"] => "Example input"},
          labels: %{config["output_name"] => output}
        }
      ])
    end

    defp example(%{recipe: "saved_responses"}) do
      Tune.JSON.pretty_encode!([
        %{
          input: %{
            user_input: "What is the return window?",
            retrieved_contexts: ["Returns are accepted within 30 days."]
          },
          expected: "30 days",
          output: "You can return the item within 30 days."
        }
      ])
    end

    defp example(_study), do: nil

    defp assign_data(socket, study, notice) do
      splits =
        if replay?(study),
          do: [test: "Test rows"],
          else: [train: "Training rows", validation: "Validation rows", test: "Test rows"]

      params = Map.new(splits, fn {s, _} -> {to_string(s), encode(study.data[s] || [])} end)
      counts = Map.new(splits, fn {s, _} -> {s, length(study.data[s] || [])} end)

      rows =
        for {role, _} <- splits,
            {row, n} <- Enum.with_index(study.data[role] || []),
            do: {role, row, n}

      opened = Enum.find(Keyword.keys(splits), hd(Keyword.keys(splits)), &(counts[&1] > 0))

      socket
      |> assign(
        study: study,
        form: to_form(params, as: :data),
        counts: counts,
        rows: rows,
        splits: splits,
        opened: opened,
        error: nil,
        error_split: nil,
        example: example(study),
        notice: notice
      )
      |> paginate(0)
    end

    defp paginate(socket, index) do
      rows = socket.assigns.rows
      page = max(0, min(index, ceil(length(rows) / 8) - 1))

      assign(socket,
        page: page,
        preview: rows |> Enum.slice(page * 8, 8) |> Enum.map(&preview_row/1)
      )
    end
  end
end
