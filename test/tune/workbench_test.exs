defmodule Tune.WorkbenchTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Tune.UI.Store

  defmodule Endpoint do
    use Phoenix.Endpoint, otp_app: :tune
    socket("/live", Phoenix.LiveView.Socket)
    plug(Plug.Session, store: :cookie, key: "_tune_test", signing_salt: "local")
    plug(Tune.UI.Router)
    def render(_, _), do: "test endpoint error"
  end

  @endpoint Endpoint

  setup do
    start_supervised!(Store)
    start_supervised!({Task.Supervisor, name: Tune.UI.TaskSupervisor})
    start_supervised!({Phoenix.PubSub, name: Tune.WorkbenchTest.PubSub})

    Application.put_env(:tune, Endpoint,
      server: false,
      secret_key_base: String.duplicate("tune", 20),
      pubsub_server: Tune.WorkbenchTest.PubSub,
      live_view: [signing_salt: "tune-workbench-test"],
      render_errors: [formats: [html: Endpoint], layout: false]
    )

    on_exit(fn -> Application.delete_env(:tune, Endpoint) end)
    start_supervised!(Endpoint)

    %{conn: build_conn()}
  end

  test "the local console provides direct access to every workspace", %{conn: conn} do
    assert {:ok, page, html} = live(conn, "/")
    refute html =~ "cdn.jsdelivr.net"
    assert html =~ "/tune.css"

    for path <- ["/", "/studies", "/datasets", "/runs", "/artifacts", "/settings"] do
      assert has_element?(page, ~s(nav a[href="#{path}"]))
      assert {:ok, _, _} = live(conn, path)
    end
  end

  test "the support example replays three real sets of recorded trials with no model calls" do
    assert {:ok, %{baseline: base, grid: grid, gepa: best}} = Tune.UI.Examples.open_agent()
    assert [study] = Store.list_studies()
    assert study.recipe == "agent_traces"

    for {run, passed} <- [{base, 30}, {grid, 60}, {best, 90}] do
      completed = finished(run.id)
      assert completed.status == :completed
      assert completed.result.calls == %{}
      observations = completed.result.observations
      assert length(observations) == 90
      assert length(Enum.uniq_by(observations, & &1.id)) == 90
      assert Enum.count(observations, &(&1.scores.completed == 1)) == passed
    end

    [row | _] = study.data.test

    assert {:error, %{message: message}} =
             Store.update_study(study.id, %{data: %{test: [row, row]}})

    assert message =~ "duplicate"
    missing = put_in(row.metadata.evidence_complete, false)
    assert {:ok, updated} = Store.update_study(study.id, %{data: %{test: [missing]}})
    assert {:ok, run} = Tune.UI.Runner.start(updated, :evaluate)
    assert [%{score_errors: %{completed: _}}] = finished(run.id).result.observations
  end

  defp finished(id, attempts \\ 1_000)
  defp finished(_id, 0), do: flunk("run did not finish")

  defp finished(id, left) do
    case Store.get_run(id) do
      %{status: state} when state in [:queued, :running] ->
        Process.sleep(10)
        finished(id, left - 1)

      run ->
        run
    end
  end

  test "compatible saved runs pair by trial, reject changed references and keep missing evidence visible" do
    assert {:ok, runs} = Tune.UI.Examples.open_agent()
    left = finished(runs.baseline.id)
    right = finished(runs.gepa.id)
    assert {:ok, report} = Tune.UI.Inspection.pair(left, right)
    assert report.metrics.completed.paired_count == 90
    assert report.metrics.completed.counts == %{improved: 60, tied: 30}
    assert 30 == length(Tune.UI.Inspection.cases(report))
    [first | rest] = right.result.observations
    changed = put_in(first.metadata.case.expected.response, "new label")

    assert {:error, _} =
             Tune.UI.Inspection.pair(left, put_in(right.result.observations, [changed | rest]))

    assert {:error, _} =
             Tune.UI.Inspection.pair(
               left,
               put_in(right.result.observations, [first, first | rest])
             )

    assert {:error, _} = Tune.UI.Inspection.pair(left, put_in(right.evidence.splits, [:train]))

    assert {:ok, incomplete} =
             Tune.UI.Inspection.pair(left, put_in(right.result.observations, rest))

    refute incomplete.complete?
    assert incomplete.metrics.completed.counts.unpaired == 1
  end

  test "a visitor can replay the support demo, inspect a trial and filter the case list", %{
    conn: conn
  } do
    {:ok, home, _} = live(conn, "/")
    assert has_element?(home, "#agent-demo")
    {:error, {:live_redirect, %{to: path}}} = home |> element("#agent-demo") |> render_click()
    for run <- Store.list_runs(), do: finished(run.id)
    assert {:ok, page, html} = live(conn, path)
    assert html =~ "30 / 90 passed"
    assert html =~ "90 / 90 passed"
    assert has_element?(page, "#case-title", "What is the ticket status?")
    assert has_element?(page, "#baseline", "No tool calls")
    assert has_element?(page, "#challenger", "lookup")
    page |> element("#tab-checks") |> render_click()
    assert has_element?(page, "#baseline", "Correct answer")
    assert has_element?(page, "#baseline", "Required tools")
    page |> element("#tab-raw") |> render_click()
    assert has_element?(page, "#challenger", "tool_calls")
    refute render(page) =~ "saved_output"
    page |> form("#case-filter", query: "retry") |> render_change()
    assert has_element?(page, "#cases button:nth-child(5)", "T-10-retry")
    refute has_element?(page, "#cases button:nth-child(6)")
    assert has_element?(page, "#case-title", "failed lookup")
    page |> element("#next-case") |> render_click()
    assert has_element?(page, "#selected-id", "T-7-retry")
    page |> form("#trial-form", trial: "3") |> render_change()
    assert has_element?(page, "#trial-form option[selected]", "Trial 3")
    page |> form("#case-filter", query: "not-a-ticket") |> render_change()
    assert render(page) =~ "No matching cases"
    page |> element("#clear-filter") |> render_click()
    assert has_element?(page, "#case-title")
    assert has_element?(page, "#run-again")
  end

  test "verification only exports a strictly improved, fully tested threshold" do
    {:ok, study} = Store.create_study(Tune.UI.Examples.routing())
    assert {:ok, started} = Tune.UI.Runner.start(study, :verify)

    assert %{status: :completed, result: result, artifact: artifact, evidence: evidence} =
             finished(started.id)

    assert result.selected == :candidate
    assert result.test.selected_score == 1
    assert result.value.threshold == 60
    assert evidence.splits == [:validation, :test]
    assert {:ok, %{threshold: 60}} = Tune.load(artifact, %{threshold: 50})
    assert {:ok, tied} = Store.update_study(study.id, %{config: %{"threshold" => 60}})
    assert {:ok, run} = Tune.UI.Runner.start(tied, :verify)
    assert %{status: :completed, result: %{selected: :baseline}, artifact: nil} = finished(run.id)

    assert {:ok, repeated} =
             Store.update_study(study.id, %{
               data: %{validation: study.data.test, test: study.data.test}
             })

    assert {:ok, failed} = Tune.UI.Runner.start(repeated, :verify)
    assert %{status: :failed, artifact: nil, error: error} = finished(failed.id)
    assert Exception.message(error) =~ "reused input"
    assert {:error, _} = Tune.UI.Runner.start(study, :evaluate, split: "train")
    assert {:ok, selected} = Tune.UI.Runner.start(study, :evaluate, split: "validation")
    assert finished(selected.id).evidence.splits == [:validation]
  end

  test "a new user can verify, compare validation, and download a verified artifact", %{
    conn: conn
  } do
    {:ok, home, _} = live(conn, "/")
    {:error, {:live_redirect, %{to: path}}} = home |> element("#routing-demo") |> render_click()
    assert {:ok, setup, _} = live(conn, path)
    assert has_element?(setup, "h2", "Optimize")
    [study] = Store.list_studies()
    {:ok, verify, _} = live(conn, "/studies/#{study.id}/verify")
    assert has_element?(verify, "h2", "Verify")
    {:error, {:live_redirect, %{to: run_path}}} = verify |> element("#verify") |> render_click()
    [started] = Store.list_runs()
    run = finished(started.id)
    assert {:ok, report, _} = live(conn, run_path)
    assert has_element?(report, "h2", "Candidate selected")
    assert has_element?(report, "a", "Inspect validation")
    assert has_element?(report, "a", "Download JSON")
    assert {:ok, comparison, _} = live(conn, run_path <> "/compare")
    assert has_element?(comparison, "#baseline", "1 / 2 passed")
    assert has_element?(comparison, "#challenger", "2 / 2 passed")
    {:ok, artifacts, _} = live(conn, "/artifacts")
    assert has_element?(artifacts, "td", "Verified")
    response = get(conn, run_path <> "/artifact")
    assert response.status == 200
    assert {:ok, restored} = Tune.Artifact.decode(response.resp_body)
    assert restored == run.artifact
    {:ok, overview, _} = live(conn, "/studies/#{study.id}")
    assert has_element?(overview, "a", "Verification")
  end

  test "the target form follows the recipe and editing the copy keeps the first study intact", %{
    conn: conn
  } do
    {:ok, new, _} = live(conn, "/studies/new")
    assert has_element?(new, "textarea[name='study[instructions]']")

    new
    |> form("#new-study", study: %{recipe: "routing"})
    |> render_change(%{"_target" => ["study", "recipe"]})

    refute has_element?(new, "input[name='study[model]']")
    assert has_element?(new, "input[name='study[threshold]']")

    new
    |> form("#new-study", study: %{name: "Custom", threshold: 35, choices: "[20, 40]"})
    |> render_submit()

    [source] = Store.list_studies()
    assert source.config == %{"threshold" => 35, "choices" => [20, 40]}
    {:ok, data, _} = live(conn, "/datasets")

    {:error, {:live_redirect, %{to: path}}} =
      data |> element("button", "Copy study") |> render_click()

    {:ok, edit, _} = live(conn, path)
    edit |> form("#target-form", study: %{threshold: 101}) |> render_submit()
    assert has_element?(edit, "[role=alert]", "threshold")
    edit |> form("#target-form", study: %{threshold: 40}) |> render_submit()
    [copy, original] = Store.list_studies()
    assert copy.config["threshold"] == 40
    assert original == source
    assert {:ok, imported, _} = live(conn, "/studies/new?recipe=agent_traces")
    assert has_element?(imported, "input[name='study[revision]']")
    refute has_element?(imported, "input[name='study[model]']")
    assert {:ok, saved, _} = live(conn, "/studies/new?recipe=saved_responses")
    assert has_element?(saved, "label", "Judge model")
  end

  test "prompt scoring keeps assertions separate from the objective and rejects invalid rules", %{
    conn: conn
  } do
    {:ok, study} = Store.create_study(Tune.UI.Examples.grounded_qa())
    {:ok, page, _} = live(conn, "/studies/#{study.id}/metrics")

    page
    |> form("#metrics", metrics: %{metric: "token_f1", assertion: "prefix", value: ""})
    |> render_submit()

    assert has_element?(page, "[role=alert]", "assertion")

    page
    |> form("#metrics", metrics: %{metric: "token_f1", assertion: "prefix", value: "The"})
    |> render_submit()

    assert has_element?(page, "[role=status]", "Metrics saved")
    updated = Store.get_study(study.id)

    assert {:ok, %{scores: scores, selector: {:score, :token_f1}}} =
             Tune.UI.Recipes.StructuredPrompt.build(updated)

    row = %Tune.Case{id: "q", input: %{}, expected: %{"output" => "red ball"}}
    by_name = Map.new(scores, &{&1.name, &1})

    assert {:ok, %{score: value}, _} =
             Tune.Score.execute(by_name.token_f1, row, %{"output" => "red"}, nil)

    assert_in_delta value, 2 / 3, 0.001

    assert {:ok, %{score: 0}, _} =
             Tune.Score.execute(by_name.assertion, row, %{"output" => "red"}, nil)

    assert {:ok, %{score: 1}, _} =
             Tune.Score.execute(by_name.assertion, row, %{"output" => "The ball"}, nil)

    assert {:error, _} =
             Store.update_study(study.id, %{
               config: Map.put(updated.config, "output_type", "boolean")
             })
  end

  test "saved responses allow a fully local reference score", %{conn: conn} do
    {:ok, study} =
      Store.create_study(%{
        name: "Replies",
        recipe: "saved_responses",
        data: %{test: [%{input: "Which city?", expected: "Paris", output: "Paris!"}]}
      })

    {:ok, metrics, _} = live(conn, "/studies/#{study.id}/metrics")
    metrics |> form("#metrics", metrics: %{metric: "normalized_match"}) |> render_submit()
    {:ok, setup, html} = live(conn, "/studies/#{study.id}/run")
    assert html =~ "No model calls"
    refute html =~ "Judge model"
    refute has_element?(setup, "a", "Optimize")
    assert {:error, {:live_redirect, _}} = setup |> form("#evaluate") |> render_submit()
    [run] = Store.list_runs()

    assert %{result: %{selected_score: 1.0, calls: %{}}, evidence: %{models: models}} =
             finished(run.id)

    assert models == %{}
  end

  test "the case editor accepts JSONL, strips trace arguments and keeps invalid edits out of storage",
       %{conn: conn} do
    {:ok, study} = Store.create_study(%{name: "Agent", recipe: "agent_traces"})
    {:ok, editor, _} = live(conn, "/studies/#{study.id}/data")
    assert has_element?(editor, "textarea[name='data[test]']")
    refute has_element?(editor, "textarea[name='data[train]']")
    [a, b | _] = Tune.UI.Examples.Support.traces("GEPA")

    private =
      put_in(a.output.tool_calls, [
        %{name: "lookup", status: "ok", arguments: %{secret: "sensitive-key"}}
      ])

    lines = JSON.encode!(private) <> "\n" <> JSON.encode!(b)
    html = editor |> form("#cases-editor", data: %{test: lines}) |> render_submit()
    assert html =~ "Data saved"
    refute html =~ "sensitive-key"
    assert [first, _] = Store.get_study(study.id).data.test
    assert first.output.tool_calls == [%{name: "lookup", status: "ok"}]
    editor |> form("#cases-editor", data: %{test: lines <> "\n{!"}) |> render_submit()
    assert has_element?(editor, "#data-test-error", "line 3")
    assert length(Store.get_study(study.id).data.test) == 2
    {:ok, preview, _} = live(conn, "/studies/#{study.id}/preview")
    assert has_element?(preview, "h2", "Saved trial")
    assert has_element?(preview, "pre", "T-6-ground")
  end

  test "the playground renders edits locally and adds a new training example only once", %{
    conn: conn
  } do
    {:ok, study} = Store.create_study(Tune.UI.Examples.grounded_qa())
    {:ok, page, _} = live(conn, "/studies/#{study.id}/preview")

    page
    |> form("#preview-form",
      preview: %{
        input: "What color is the sky?",
        instructions: "Give one color.",
        expected: "blue"
      }
    )
    |> render_submit()

    assert has_element?(page, "#messages", "Give one color.")
    assert has_element?(page, "#messages", "What color is the sky?")
    assert Store.get_study(study.id) == study
    page |> element("#add-example") |> render_click()
    assert has_element?(page, "[role=status]", "Training case added")
    updated = Store.get_study(study.id)
    assert length(updated.data.train) == 3
    assert List.last(updated.data.train).labels == %{"output" => "blue"}
    assert updated.config == study.config
    page |> element("#add-example") |> render_click()
    assert has_element?(page, "[role=alert]", "already")
    assert Store.get_study(study.id) == updated
    assert Store.list_runs() == []
  end

  test "experiment history pairs evaluations offline and drills into a failed matrix cell", %{
    conn: conn
  } do
    {:ok, group} = Tune.UI.Examples.open_agent()
    for run <- Map.values(group), do: finished(run.id)
    {:ok, runs, _} = live(conn, "/runs?candidate=#{group.grid.id}")
    assert has_element?(runs, "#pair-form select[name=candidate] option[selected]", "Grid")

    {:error, {:live_redirect, %{to: path}}} =
      runs |> form("#pair-form", baseline: group.gepa.id) |> render_submit()

    {:ok, compare, _} = live(conn, path)
    assert has_element?(compare, "#baseline", "GEPA")
    assert has_element?(compare, "#challenger", "Grid")
    compare |> element("#show-matrix") |> render_click()
    compare |> form("#case-filter", status: "regressed") |> render_change()
    assert has_element?(compare, "#matrix", "T-6-retry")
    refute has_element?(compare, "#matrix", "T-6-lookup")
    compare |> element("#matrix button[data-id='T-6-retry'][data-trial='2']") |> render_click()
    assert has_element?(compare, "#trial-form option[selected]", "Trial 2")
    assert has_element?(compare, "#challenger", "Unavailable")
    assert length(Store.list_runs()) == 3

    assert {:error, {:live_redirect, %{to: again}}} =
             compare |> element("#run-again") |> render_click()

    [retry | _] = Store.list_runs()
    assert again =~ retry.id

    assert finished(retry.id).result.selected_score ==
             finished(group.grid.id).result.selected_score
  end

  test "an evaluation report pages through trials and filters failed checks", %{conn: conn} do
    {:ok, group} = Tune.UI.Examples.open_agent()
    run = finished(group.baseline.id)
    assert run.progress.rows == 90
    {:ok, page, _} = live(conn, "/runs/#{run.id}")
    assert has_element?(page, "#row-results", "30 / 90 passed")
    assert has_element?(page, "#row-results", "1–10 of 90")
    assert has_element?(page, "#row-results", "T-6-ground#1")
    page |> element("#next-rows") |> render_click()
    assert has_element?(page, "#row-results", "11–20 of 90")
    refute has_element?(page, "#row-results", "T-6-ground#1")
    page |> form("#row-filter", outcome: "fail") |> render_change()
    assert has_element?(page, "#row-results", "1–10 of 60")
    refute has_element?(page, "#row-results", "T-6-restricted#1")
    page |> form("#row-filter", query: "T-6-lookup") |> render_change()
    assert has_element?(page, "#row-results", "1–3 of 3")
    assert has_element?(page, "#row-results", "T-6-lookup#2")
  end

  test "the artifact view identifies the selected learned value even if the study changes", %{
    conn: conn
  } do
    {:ok, study} = Store.create_study(Tune.UI.Examples.routing())
    {:ok, first} = Tune.UI.Runner.start(study, :verify)
    assert finished(first.id).artifact.parameters == %{"threshold" => 60}
    {:ok, _} = Store.update_study(study.id, %{name: "New routing", config: %{"threshold" => 10}})
    {:ok, report, _} = live(conn, "/runs/#{first.id}")
    assert has_element?(report, "#learned-values", "threshold")
    assert has_element?(report, "#learned-values", "60")
    assert {:ok, history, _} = live(conn, "/runs")
    assert has_element?(history, ~s(a[href="/runs/#{first.id}"]), "Threshold 50 → 60")
    {:ok, page, _} = live(conn, "/artifacts")
    assert has_element?(page, "#artifact-#{first.id}", "Ticket routing")
    assert has_element?(page, "#artifact-#{first.id}", "threshold")
    assert has_element?(page, "#artifact-#{first.id}", "60")
    assert has_element?(page, "#artifact-#{first.id}", "Verified")
  end

  test "the home gallery has an offline example for saved responses", %{conn: conn} do
    {:ok, home, _} = live(conn, "/")
    {:error, {:live_redirect, %{to: path}}} = home |> element("#responses-demo") |> render_click()
    assert {:ok, setup, html} = live(conn, path)
    assert html =~ "No model calls"
    refute html =~ "Model-call limit"
    {:error, {:live_redirect, _}} = setup |> form("#evaluate") |> render_submit()
    [started] = Store.list_runs()
    result = finished(started.id).result
    assert result.calls == %{}
    assert length(result.observations) == 3
    assert_in_delta result.selected_score, 2 / 3, 0.0001
  end

  test "pairing keeps different judges and incompatible candidate choices apart", %{conn: conn} do
    {:ok, study} = Store.create_study(Tune.UI.Examples.routing())
    {:ok, a} = Tune.UI.Runner.start(study, :evaluate)
    {:ok, alt} = Store.update_study(study.id, %{config: %{"threshold" => 60}})
    {:ok, b} = Tune.UI.Runner.start(alt, :evaluate)
    {:ok, other} = Tune.UI.Runner.start(alt, :evaluate, split: :validation)
    assert finished(other.id).status == :completed
    left = finished(a.id)
    right = finished(b.id)
    assert {:ok, _} = Tune.UI.Inspection.pair(left, right)
    changed = put_in(right.evidence.models, %{"judge (accuracy)" => %{"model" => "different"}})
    assert {:error, reason} = Tune.UI.Inspection.pair(left, changed)
    assert reason =~ "judge"
    {:ok, page, _} = live(conn, "/runs/#{b.id}/compare?baseline=#{a.id}")
    refute has_element?(page, "#candidate-form")
    assert has_element?(page, "#case-title", "Ticket risk · 55")
    assert has_element?(page, "#baseline", "Threshold 50")
    assert has_element?(page, "#challenger", "Threshold 60")
  end

  test "a strategy change updates the example options and keeps the other draft values", %{
    conn: conn
  } do
    {:ok, study} = Store.create_study(Tune.UI.Examples.grounded_qa())
    {:ok, page, _} = live(conn, "/studies/#{study.id}/settings")

    page
    |> form("#target-form", study: %{name: "Edited", strategy: "gepa"})
    |> render_change(%{"_target" => ["study", "strategy"]})

    assert has_element?(page, "#target-form textarea[name='study[strategy_options]']", "{}")
    page |> form("#target-form") |> render_submit()
    changed = Store.get_study(study.id)
    assert changed.name == "Edited"
    assert changed.config["strategy"] == "gepa"
    assert changed.config["strategy_options"] == %{}
    assert changed.config["limits"] == study.config["limits"]
    {:ok, metrics, _} = live(conn, "/studies/#{study.id}/metrics")
    metrics |> form("#metrics", metrics: %{assertion: "none", value: "stale"}) |> render_submit()
    assert Store.get_study(study.id).config["value"] == ""
  end

  test "a comparison can be resumed from the study and experiments without a new run", %{
    conn: conn
  } do
    {:ok, group} = Tune.UI.Examples.open_agent()
    for run <- Map.values(group), do: finished(run.id)

    path =
      "/runs/#{group.gepa.id}/compare?baseline=#{group.baseline.id}&case=T-6-lookup&trial=2&view=raw"

    assert {:ok, page, _} = live(conn, path)
    assert has_element?(page, "#trial-form option[selected]", "Trial 2")
    assert has_element?(page, "#tab-raw[aria-pressed='true']")
    assert {:ok, runs, _} = live(conn, "/runs")
    assert has_element?(runs, ~s(a[href="#{path}"]), "Baseline")
    assert {:ok, overview, _} = live(conn, "/studies/#{group.gepa.study_id}")
    assert has_element?(overview, ~s(a[href="#{path}"]), "Resume comparison")
    assert length(Store.list_runs()) == 3
  end

  test "a regression filter selects the affected trial when outcomes vary within a case", %{
    conn: conn
  } do
    [first, second | _] = Tune.UI.Examples.Support.traces("GEPA")
    attrs = %{name: "Mixed", recipe: "agent_traces", data: %{test: [first, second]}}
    {:ok, original} = Store.create_study(attrs)
    {:ok, a} = Tune.UI.Runner.start(original, :evaluate)

    {:ok, changed} =
      Store.update_study(original.id, %{
        data: %{test: [first, put_in(second.output.response, "wrong")]}
      })

    {:ok, b} = Tune.UI.Runner.start(changed, :evaluate)
    for run <- [a, b], do: finished(run.id)
    {:ok, compare, _} = live(conn, "/runs/#{b.id}/compare?baseline=#{a.id}")
    assert has_element?(compare, "#challenger", "Pass")
    compare |> form("#case-filter", status: "regressed") |> render_change()
    assert has_element?(compare, "#trial-form option[selected]", "Trial 2")
    assert has_element?(compare, "#challenger", "Fail")
    assert has_element?(compare, "#challenger", "wrong")
  end

  test "static assets ship locally and a bad link cannot select a different study", %{conn: conn} do
    response = get(conn, "/tune.css")
    assert response.status == 200
    assert [type] = Plug.Conn.get_resp_header(response, "content-type")
    assert type =~ "text/css"
    assert response.resp_body =~ ".btn"
    refute response.resp_body =~ "https://cdn."
    assert {:error, {:live_redirect, %{to: "/runs"}}} = live(conn, "/runs/missing/compare")
    assert {:error, {:live_redirect, %{to: "/studies"}}} = live(conn, "/studies/missing/verify")
  end

  test "a preview cannot add a case with an outdated signature and shows only the draft settings",
       %{conn: conn} do
    {:ok, study} = Store.create_study(Tune.UI.Examples.grounded_qa())
    {:ok, page, _} = live(conn, "/studies/#{study.id}/preview")

    page
    |> form("#preview-form",
      preview: %{input: "A new input", expected: "result", instructions: "Return text"}
    )
    |> render_submit()

    assert has_element?(page, "#pipeline", "Tune.UI.Store.get_study")
    assert has_element?(page, "#pipeline", "Return text")
    refute has_element?(page, "#pipeline", "strategy_options")

    {:ok, edited} =
      Store.update_study(study.id, %{config: Map.put(study.config, "input_name", "query")})

    page |> element("#add-example") |> render_click()
    assert has_element?(page, "[role=alert]", "target changed")
    assert Store.get_study(study.id) == edited
  end

  test "the routing playground checks range boundaries without editing the saved target", %{
    conn: conn
  } do
    {:ok, study} = Store.create_study(%{name: "Boundary", recipe: "routing"})
    {:ok, empty, _} = live(conn, "/studies/#{study.id}/preview")
    assert has_element?(empty, "[role=alert]", "add at least one data row")
    {:ok, editor, _} = live(conn, "/studies/#{study.id}/data")
    editor |> form("#cases-editor", data: %{test: "[1]"}) |> render_submit()
    assert has_element?(editor, "#data-test-error", "ticket")
    single = JSON.encode!(%{id: "boundary", input: 50, expected: "review"})
    editor |> form("#cases-editor", data: %{test: single}) |> render_submit()
    assert has_element?(editor, "[role=status]", "Data saved")
    {:ok, preview, _} = live(conn, "/studies/#{study.id}/preview")
    assert has_element?(preview, "section p", "review")
    preview |> form("#preview-form", preview: %{risk: "49", threshold: "50"}) |> render_submit()
    assert has_element?(preview, "section p", "standard")
    preview |> form("#preview-form", preview: %{risk: "100", threshold: "101"}) |> render_submit()
    assert has_element?(preview, "[role=alert]", "0 to 100")
    refute has_element?(preview, "section p", "standard")
    assert Store.get_study(study.id).config == study.config
    assert Store.list_runs() == []
  end

  test "the editor keeps all earlier cases on oversized imports and pages through saved trials",
       %{conn: conn} do
    {:ok, study} = Store.create_study(%{name: "Import", recipe: "saved_responses"})

    rows =
      for n <- 1..9,
          do: %{id: "q#{n}", input: "input #{n}", expected: "ok", output: "answer #{n}"}

    {:ok, editor, _} = live(conn, "/studies/#{study.id}/data")
    editor |> form("#cases-editor", data: %{test: JSON.encode!(rows)}) |> render_submit()
    assert has_element?(editor, "summary", "q8")
    refute has_element?(editor, "summary", "q9")
    editor |> element("button", "Next →") |> render_click()
    assert has_element?(editor, "summary", "q9")

    oversized =
      Enum.map_join(1..1001, "\n", fn n -> JSON.encode!(%{input: n, output: "response"}) end)

    editor |> form("#cases-editor", data: %{test: oversized}) |> render_submit()
    assert has_element?(editor, "#data-test-error", "1,000")
    editor |> form("#cases-editor", data: %{test: "false"}) |> render_submit()
    assert has_element?(editor, "#data-test-error", "array")
    assert length(Store.get_study(study.id).data.test) == 9
    {:ok, saved, _} = live(conn, "/studies/#{study.id}/preview")
    saved |> form("#saved-trial", row: "8") |> render_change()
    assert has_element?(saved, "pre", "answer 9")
    refute has_element?(saved, "pre", "answer 1")
  end

  test "typed prompts stage only valid expected values without calling the model", %{conn: conn} do
    for {kind, label, value} <- [
          {"integer", "7", 7},
          {"float", "0.5", 0.5},
          {"boolean", "false", false}
        ] do
      {:ok, study} =
        Store.create_study(%{
          name: kind,
          recipe: "structured_prompt",
          config: %{"output_type" => kind}
        })

      assert {:ok, _, _} = live(conn, "/studies/#{study.id}/data")
      {:ok, page, _} = live(conn, "/studies/#{study.id}/preview")

      page
      |> form("#preview-form", preview: %{input: "Example", expected: "invalid"})
      |> render_submit()

      assert has_element?(page, "[role=alert]", "Expected output must be")
      refute has_element?(page, "#add-example")

      page
      |> form("#preview-form", preview: %{input: "Example", expected: label})
      |> render_submit()

      page |> element("#add-example") |> render_click()
      [row] = Store.get_study(study.id).data.train
      assert row.labels == %{"output" => value}
      {:ok, pipeline} = Tune.UI.Recipes.StructuredPrompt.build(study)
      [score] = pipeline.scores
      reference = %Tune.Case{id: "example", input: row.inputs, expected: row.labels}
      assert {:ok, %{score: 1.0}, _} = Tune.Score.execute(score, reference, row.labels, nil)
    end

    assert Store.list_runs() == []
  end

  test "case-sensitive assertions score the right field independently of normalized match" do
    for {kind, text, expected} <- [
          {"contains", "ready", 1},
          {"excludes", "READY", 1},
          {"suffix", "ready", 0}
        ] do
      config = %{
        "metric" => "normalized_match",
        "output_name" => "text",
        "assertion" => kind,
        "value" => text
      }

      {:ok, study} =
        Store.create_study(%{name: kind, config: config, recipe: "structured_prompt"})

      {:ok, pipeline} = Tune.UI.Recipes.StructuredPrompt.build(study)
      metrics = Map.new(pipeline.scores, &{&1.name, &1})
      row = %Tune.Case{id: "example", input: %{}, expected: %{"text" => "Ready"}}
      output = %{"text" => "ready!"}

      assert {:ok, %{score: 1.0}, _} =
               Tune.Score.execute(metrics.normalized_match, row, output, nil)

      assert {:ok, %{score: actual}, _} = Tune.Score.execute(metrics.assertion, row, output, nil)
      assert actual == expected
    end
  end

  test "changed and failed filters find the right response and keep unpaired cases visible", %{
    conn: conn
  } do
    {:ok, study} = Store.create_study(Tune.UI.Examples.responses())
    {:ok, first} = Tune.UI.Runner.start(study, :evaluate)
    [capital, river, _] = study.data.test

    {:ok, updated} =
      Store.update_study(study.id, %{
        data: %{test: [%{capital | output: "Lyon"}, %{river | output: "Thames"}]}
      })

    {:ok, second} = Tune.UI.Runner.start(updated, :evaluate)
    for run <- [first, second], do: finished(run.id)
    {:ok, page, _} = live(conn, "/runs/#{second.id}/compare?baseline=#{first.id}")
    assert has_element?(page, "[role=alert]", "Incomplete")
    page |> form("#case-filter", status: "failed") |> render_change()
    assert has_element?(page, "#cases button", "capital")
    refute has_element?(page, "#cases button", "river")
    page |> form("#case-filter", status: "changed") |> render_change()
    assert has_element?(page, "#cases button", "river")
    refute has_element?(page, "#cases button", "currency")
    page |> form("#case-filter", status: "unpaired") |> render_change()
    assert has_element?(page, "#case-title", "currency")
    assert has_element?(page, "#challenger", "No matching observation")
    assert {:ok, history, _} = live(conn, "/runs?q=#{study.id}")
    history |> form("#pair-form", baseline: first.id, candidate: first.id) |> render_submit()
    assert has_element?(history, "[role=alert]", "different runs")
    history |> form("#experiment-filter", mode: "verify") |> render_change()
    assert render(history) =~ "No runs match"
    assert length(Store.list_runs()) == 2
  end
end
