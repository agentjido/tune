defmodule Tune.Checks.GitHub do
  @moduledoc "Read the required jobs and branch controls for Tune's current main revision."

  alias Plumbline.Plugins.GitHub.Repository

  @profile [
    repo: "agentjido/tune",
    branch: "main",
    app_id: 15_368,
    required_checks: [
      "CI / Test / 27 - 1.18.4",
      "CI / Test / 29 - 1.20.4",
      "Plumbline standard"
    ]
  ]
  @facts ~w(github.branch_protected github.branch.pr_required github.branch.force_push_blocked
    github.branch.deletion_blocked github.branch.checks_required github.ci.required_checks
    github.actions.default_token github.actions.pr_approval)

  def profile, do: @profile

  def checks do
    Repository.checks([only: [:branch, :ci, :actions]] ++ @profile)
    |> Enum.filter(&(&1.fact in @facts))
  end

  def read(path, command \\ &System.cmd/3) do
    pages = String.contains?(path, ["/rules/branches/", "/check-runs?"])
    flags = if pages, do: ["--paginate", "--slurp"], else: []
    args = ["api", "--hostname", "github.com", "--method", "GET", path | flags]

    case command.("gh", args, stderr_to_stdout: true, env: [{"GH_PROMPT_DISABLED", "1"}]) do
      {json, 0} -> decode(JSON.decode(json), pages)
      _ -> {:error, :read_failed}
    end
  end

  defp decode({:ok, data}, false) when is_map(data), do: {:ok, data}

  defp decode({:ok, pages}, true) when is_list(pages) do
    cond do
      Enum.all?(pages, &is_list/1) ->
        {:ok, Enum.concat(pages)}

      Enum.all?(pages, &match?(%{"check_runs" => runs} when is_list(runs), &1)) ->
        {:ok, %{"check_runs" => Enum.flat_map(pages, & &1["check_runs"])}}

      true ->
        {:error, :invalid_response}
    end
  end

  defp decode(_, _), do: {:error, :invalid_response}
end
