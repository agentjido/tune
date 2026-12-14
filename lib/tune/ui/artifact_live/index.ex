if Code.ensure_loaded?(PhoenixPlayground) do
  defmodule Tune.UI.ArtifactLive.Index do
    @moduledoc false
    use Tune.UI.Web, :live_view

    @impl true
    def mount(_params, _session, socket) do
      runs = Tune.UI.Store.list_runs() |> Enum.filter(& &1.artifact)

      {history, _} =
        runs
        |> Enum.reverse()
        |> Enum.map_reduce(%{}, fn run, previous ->
          change = changes(previous[run.study_id], run)
          {{run, change}, Map.put(previous, run.study_id, run)}
        end)

      {:ok, assign(socket, runs: Enum.reverse(history))}
    end

    defp changes(nil, _), do: nil

    defp changes(previous, current) do
      summary =
        case Tune.Artifact.diff(previous.artifact, current.artifact) do
          {:ok, []} -> "No learned values changed"
          {:ok, names} -> Enum.join(names, ", ")
          {:error, _} -> "Different target contract"
        end

      %{id: previous.id, summary: summary}
    end

    @impl true
    def render(assigns) do
      ~H"""
      <.shell title="Artifacts" active="artifacts" subtitle="Learned values and prompt versions. Review the run evidence before using a download.">
        <p :if={@runs == []} class="text-gray-400">A completed tuning run will appear here.</p>
        <div :if={@runs != []} class="overflow-x-auto rounded-lg border border-gray-700 bg-white/[0.02]">
          <table class="table">
            <thead>
              <tr><th>Study</th><th>Evidence</th><th class="hidden md:table-cell">Learned values</th><th class="hidden lg:table-cell">Change</th><th></th></tr>
            </thead>
            <tbody>
              <tr :for={{run, change} <- @runs} id={"artifact-#{run.id}"}>
                <td class="max-w-44 wrap-anywhere">
                  <a class="font-semibold hover:text-emerald-300" href={"/studies/#{run.study_id}"}>{if run.evidence, do: run.evidence.study_name, else: run.study_id}</a>
                  <div class="mt-1">
                    <a class="font-mono text-emerald-300 hover:underline" href={"/runs/#{run.id}"}>{run.id} ↗</a>
                  </div>
                  <time class="text-xs text-gray-400">{Calendar.strftime(run.inserted_at, "%b %d %H:%M UTC")}</time>
                </td>
                <td class="align-middle">
                  <span :if={run.mode == :verify} class="text-emerald-300">Verified</span>
                  <span :if={run.mode != :verify} class="text-amber-200">{if run.status == :partial, do: "Partial search", else: "Candidate"}</span>
                  <div class="mt-1 text-xs text-gray-400">Artifact v{run.artifact.version}</div>
                  <div class="md:hidden"><.learned_values id={"mobile-#{run.id}"} artifact={run.artifact}/></div>
                  <div class="mt-1 text-xs lg:hidden"><.change change={change}/></div>
                </td>
                <td class="hidden max-w-80 md:table-cell"><.learned_values id={"values-#{run.id}"} artifact={run.artifact}/></td>
                <td class="hidden lg:table-cell"><.change change={change}/></td>
                <td class="text-right"><a class="btn btn-sm btn-ghost" href={"/runs/#{run.id}/artifact"}>Download</a></td>
              </tr>
            </tbody>
          </table>
        </div>
      </.shell>
      """
    end

    defp change(assigns) do
      ~H"""
      <span :if={!@change}>First artifact</span>
      <span :if={@change}>
        {@change.summary} · <a href={"/runs/#{@change.id}"} class="link">{@change.id}</a>
      </span>
      """
    end
  end
end
