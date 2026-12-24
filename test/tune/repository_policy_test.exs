if Code.ensure_loaded?(Plumbline) and function_exported?(Plumbline, :assess, 2) do
  Code.require_file("../../checks/repository.exs", __DIR__)

  defmodule Tune.RepositoryPolicyTest do
    use ExUnit.Case, async: true

    alias Plumbline.Assessment
    alias Tune.Checks.{GitHub, Repository}

    @sha String.duplicate("a", 40)
    @jobs "commits/#{@sha}/check-runs?app_id=15368&filter=latest&per_page=100"
    @job %{
      "app" => %{"id" => 15_368},
      "head_sha" => @sha,
      "status" => "completed",
      "conclusion" => "success"
    }
    @unprotected %{
      "" => %{"default_branch" => "main"},
      "branches/main" => %{"name" => "main", "commit" => %{"sha" => @sha}, "protected" => false},
      "rules/branches/main" => [[]],
      "branches/main/protection" => {"gh: Branch not protected (HTTP 404)\n", 1},
      @jobs => [
        %{
          "check_runs" => [
            Map.put(@job, "name", "CI / Test / 27 - 1.18.4"),
            Map.put(@job, "name", "CI / Test / 29 - 1.20.4")
          ]
        },
        %{"check_runs" => [Map.put(@job, "name", "Plumbline standard")]}
      ],
      "actions/permissions/workflow" => %{
        "default_workflow_permissions" => "read",
        "can_approve_pull_request_reviews" => false
      }
    }

    test "required job names follow the checked-in matrix and the standard job" do
      {:ok, _} = Application.ensure_all_started(:yamerl)

      [%{"jobs" => jobs}] =
        :yamerl_constr.file(~c".github/workflows/ci.yml",
          str_node_as_binary: true,
          map_node_format: :map
        )

      matrix = JSON.decode!(jobs["ci"]["with"]["test_matrix"])

      tests =
        for pair <- matrix,
            do: "#{jobs["ci"]["name"]} / Test / #{pair["otp"]} - #{pair["elixir"]}"

      profile = GitHub.profile()
      assert profile[:required_checks] == tests ++ [jobs["standard"]["name"]]
      assert profile[:app_id] == 15_368
      assert profile[:repo] == "agentjido/tune"
    end

    test "the local standard enforces coverage, type checks, behavior and API contracts" do
      standard = Repository.standard(false)
      checks = Map.new(standard.checks, &{&1.fact, &1})
      assert checks["coverage"].rule == %{min: 93}

      for key <-
            ~w(compile format test credo dialyzer verified_export public_api.changed public_api.missing
                     test_suite.replay test_suite.program test_suite.selection test_suite.selection_cases) do
        assert checks[key].required
      end

      focused = Plumbline.Config.focus!(standard, "coverage")
      assessment = Plumbline.assess(focused, %{"test" => 0, "coverage" => 92.99})
      assert [%{fact: "coverage", gap: 0.01}] = Assessment.climb(assessment)
      refute Assessment.passed?(assessment)
      assert Assessment.passed?(Plumbline.assess(focused, %{"test" => 0, "coverage" => 93}))
    end

    test "missing local evidence cannot pass" do
      assessment = Plumbline.assess(Repository.standard(false), %{})
      refute Assessment.passed?(assessment)
      assert Enum.all?(assessment.results, &(&1.status == :unknown))
    end

    test "unprotected main fails even when all jobs passed" do
      assessment = collect(@unprotected)
      refute Assessment.passed?(assessment)

      assert [%{fact: "github.branch_protected", evidence: %{sha: @sha}} | _] =
               gaps = Assessment.climb(assessment)

      assert length(gaps) == 5

      assert Enum.all?(
               gaps,
               &(&1.status == :drift and String.starts_with?(&1.fact, "github.branch"))
             )

      assert row(assessment, "github.ci.required_checks").status == :met
    end

    test "a summary, a previous commit and a different app cannot supply a passing test" do
      test_job = Map.put(@job, "name", "CI / Test / 27 - 1.18.4")
      standard = Map.put(@job, "name", "Plumbline standard")

      runs = [
        Map.put(@job, "name", "CI / Summary"),
        %{test_job | "head_sha" => String.duplicate("b", 40)},
        %{test_job | "app" => %{"id" => 2}},
        %{standard | "conclusion" => "failure"}
      ]

      result = collect(Map.put(@unprotected, @jobs, [%{"check_runs" => runs}]))
      assert row(result, "github.ci.required_checks").status == :unknown

      failed =
        put_in(@unprotected, [@jobs, Access.at(1), "check_runs"], [
          %{standard | "conclusion" => "failure"}
        ])

      assert row(collect(failed), "github.ci.required_checks").status == :drift
    end

    test "classic protection and active rules on another page can satisfy the same policy" do
      rules = [
        [%{"type" => "pull_request"}, %{"type" => "deletion"}],
        [
          %{
            "type" => "required_status_checks",
            "parameters" => %{
              "required_status_checks" => [
                %{"context" => "Plumbline standard", "integration_id" => 15_368}
              ]
            }
          }
        ]
      ]

      classic = %{
        "allow_force_pushes" => %{"enabled" => false},
        "required_status_checks" => %{
          "checks" => [
            %{"context" => "CI / Test / 27 - 1.18.4", "app_id" => 15_368},
            %{"context" => "CI / Test / 29 - 1.20.4", "app_id" => 15_368}
          ]
        }
      }

      responses =
        @unprotected
        |> put_in(["branches/main", "protected"], true)
        |> Map.put("rules/branches/main", rules)
        |> Map.put("branches/main/protection", classic)

      assert Assessment.passed?(collect(responses))

      other =
        put_in(responses, ["branches/main/protection", "required_status_checks", "checks"], [
          %{"context" => "CI / Test / 27 - 1.18.4", "app_id" => 15_368},
          %{"context" => "CI / Test / 29 - 1.20.4", "app_id" => 1}
        ])

      assessment = collect(other)
      assert [%{fact: "github.branch.checks_required"}] = Assessment.climb(assessment)
    end

    test "denied reads and generic 404 responses do not prove that a control is off" do
      for message <- ["gh: Not Found (HTTP 404)", "gh: Forbidden (HTTP 403)"] do
        responses =
          @unprotected
          |> put_in(["branches/main", "protected"], true)
          |> Map.put("branches/main/protection", {message, 1})

        assessment = collect(responses)
        row = Enum.find(assessment.results, &(&1.fact == "github.branch.pr_required"))
        assert %{status: :unknown, reason: :collection_error, action: :blocked} = row
        assert Map.has_key?(assessment.errors, row.fact)
        refute Assessment.passed?(assessment)
      end
    end

    test "incomplete rules and pending jobs leave their own evidence unknown" do
      pending = @job |> Map.put("name", "Plumbline standard") |> Map.put("status", "in_progress")

      responses =
        @unprotected
        |> Map.put("rules/branches/main", [[%{"type" => "required_status_checks"}]])
        |> Map.put(@jobs, [%{"check_runs" => [pending]}])

      assessment = collect(responses)
      rows = Map.new(assessment.results, &{&1.fact, &1})
      assert %{status: :unknown, reason: :missing_evidence} = rows["github.ci.required_checks"]

      assert %{status: :unknown, reason: :collection_error} =
               rows["github.branch.checks_required"]

      assert %{status: :met} = rows["github.actions.default_token"]
    end

    test "the shared GitHub plugin binds the branch revision and isolates workflow errors" do
      bad_sha = put_in(@unprotected, ["branches/main", "commit", "sha"], "abc")
      snapshot = collect(Map.delete(bad_sha, @jobs))
      assert row(snapshot, "github.branch_protected").evidence.sha == nil
      assert snapshot.errors["github.ci.required_checks"] == :missing_head_sha
      assert row(snapshot, "github.actions.pr_approval").actual == false

      denied =
        Map.put(@unprotected, "actions/permissions/workflow", {"gh: Forbidden (HTTP 403)", 1})

      result = collect(denied)

      assert Enum.sort(Map.keys(result.errors)) == [
               "github.actions.default_token",
               "github.actions.pr_approval"
             ]

      assert row(result, "github.branch_protected").status == :drift
    end

    test "remote facts cannot replace local evidence" do
      local = Repository.standard(false).checks
      combined = Repository.standard(true).checks
      assert Enum.take(combined, length(local)) == local
      remote = Enum.drop(combined, length(local))
      assert length(remote) == 8
      assert Enum.all?(remote, &String.starts_with?(&1.fact, "github."))

      refute Assessment.passed?(
               Plumbline.assess(Repository.standard(true), %{"github.branch_protected" => true})
             )
    end

    defp row(assessment, key), do: Enum.find(assessment.results, &(&1.fact == key))

    defp collect(responses) do
      command = fn "gh",
                   [
                     "api",
                     "--hostname",
                     "github.com",
                     "--method",
                     "GET",
                     "repos/agentjido/tune" <> suffix | options
                   ],
                   _opts ->
        path = String.trim_leading(suffix, "/")

        if path in ["rules/branches/main", @jobs],
          do: assert(options == ["--paginate", "--slurp"])

        case Map.fetch!(responses, path) do
          {_, _} = error -> error
          data -> {JSON.encode!(data), 0}
        end
      end

      Plumbline.Project.assess(
        standard: Plumbline.Standard.new!("remote", GitHub.checks()),
        reader: &GitHub.read(&1, command)
      )
    end
  end
end
