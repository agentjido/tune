study =
  Tune.new(%{weight: 1}, run: fn config, value -> config.weight * value end)
  |> Tune.data(validation: [2], test: [3])
  |> Tune.score(:value, & &1)
  |> Tune.vary(weight: 1..3)
  |> Tune.search(:grid)

{:ok, %Tune.Evaluation{selected_score: 3.0}} = Tune.evaluate(study)
{:ok, winner} = Tune.tune(study)
{:ok, verified} = Tune.verify(study)
{:ok, artifact} = Tune.dump_verified(verified)
{:ok, encoded} = Tune.Artifact.encode(artifact)
{:ok, decoded} = Tune.Artifact.decode(encoded)
{:ok, %{weight: 3}} = Tune.load(decoded, %{weight: 1})
{:ok, tie} = study |> Tune.vary(weight: [1]) |> Tune.verify()
:keep_baseline = Tune.dump_verified(tie)

{:ok, %Tune.Comparison{challenger: %Tune.Evaluation{selected_score: 9.0}}} =
  Tune.compare(study, winner, split: :test)

for {app, _, _} <- Application.loaded_applications() do
  false = app in [:imp, :jido, :jidoka]
end

if System.get_env("TUNE_SMOKE_SOURCE") do
  Code.require_file("../../examples/04_eval/04_07_agent_evidence/example.ex", __DIR__)
  {:ok, report} = apply(Tune.Examples.AgentEvidence, :replay, [])
  true = report.forward.passed
  false = report.reverse.passed
  1 = report.deleted.incomplete
  true = report.guess.totals.calls == %{} and report.verified.totals.calls == %{}
end

case System.fetch_env!("TUNE_SMOKE_MODE") do
  "core" ->
    false = Code.ensure_loaded?(PhoenixPlayground)
    false = Code.ensure_loaded?(Tune.UI.Router)

  "workbench" ->
    true = Code.ensure_loaded?(Mix.Tasks.Tune.Ui)

    try do
      {:ok, _pid} = Tune.UI.start(port: 0, open_browser: false)
      {:ok, {{127, 0, 0, 1}, port}} = PhoenixPlayground.Endpoint.server_info(:http)

      {:ok, {{_, 200, _}, _, body}} =
        :httpc.request(:get, {~c"http://127.0.0.1:#{port}/", []}, [timeout: 5_000],
          body_format: :binary
        )

      true = String.contains?(body, "New study")
      true = String.contains?(body, ~s(href="/tune.css"))

      {:ok, {{_, 200, _}, _, css}} =
        :httpc.request(:get, {~c"http://127.0.0.1:#{port}/tune.css", []}, [timeout: 5_000],
          body_format: :binary
        )

      true = byte_size(css) > 0
      ^css = File.read!(Application.app_dir(:tune, "priv/tune.css"))
    after
      System.no_halt(false)
      Supervisor.terminate_child(PhoenixPlayground.Application, PhoenixPlayground)
    end
end

IO.puts("Tune consumer smoke check passed.")
