defmodule Tune.MixProject do
  use Mix.Project

  @version "0.6.0"
  @source_url "https://github.com/agentjido/tune"
  @description "Evaluation and search pipelines for Elixir"

  def project do
    checks = if Version.match?(System.version(), "~> 1.20"), do: [:dev, :test], else: []
    local = if Mix.env() in checks, do: System.get_env("TUNE_PLUMBLINE_PATH")
    plt_apps = if Mix.env() == :test and :test in checks, do: [:mix, :plumbline], else: [:mix]

    [
      app: :tune,
      build_path: if(local, do: "_build/policy", else: "_build"),
      version: @version,
      elixir: "~> 1.18",
      description: @description,
      start_permanent: Mix.env() == :prod,
      elixirc_paths: elixirc_paths(Mix.env()),
      deps: deps(checks, local),
      test_coverage: [
        ignore_modules: [~r/^Tune\.(Examples|TestSupport)\./],
        summary: [threshold: 90]
      ],
      aliases: aliases() ++ if(checks == [], do: [test: &test_without_plumbline/1], else: []),
      dialyzer: [plt_add_apps: plt_apps, exclude_paths: ["test/support"]],
      name: "Tune",
      source_url: @source_url,
      package: package(),
      docs: docs()
    ]
  end

  defp docs do
    published_guides =
      guide_toc()
      |> Enum.map(fn {section, guides} ->
        {section, Enum.filter(guides, fn {_title, path} -> File.regular?(path) end)}
      end)
      |> Enum.reject(fn {_section, guides} -> guides == [] end)

    guide_extras =
      for {_section, guides} <- published_guides,
          {title, path} <- guides,
          do: {path, title: title}

    guide_groups =
      for {section, guides} <- published_guides, do: {section, Enum.map(guides, &elem(&1, 1))}

    project_pages = ["CHANGELOG.md", "CONTRIBUTING.md", "SECURITY.md"]

    [
      main: "readme",
      source_ref: "v#{@version}",
      extra_section: "Guides",
      groups_for_modules: [
        "Studies and results": [
          Tune,
          Tune.Case,
          Tune.Candidate,
          Tune.Result,
          Tune.Comparison,
          Tune.Evaluation,
          Tune.Observation,
          Tune.Artifact,
          Tune.Prepared
        ],
        "Programs and predictions": [
          Tune.Program,
          Tune.Predictor,
          Tune.Prediction,
          Tune.Parameter,
          Tune.Signature,
          Tune.Field,
          Tune.Step,
          Tune.Demo,
          Tune.Execution,
          Tune.KNN,
          Tune.Ensemble
        ],
        "Models and adapters": [Tune.Runtime, Tune.ModelConfig, ~r/^Tune\.Adapter(\.|$)/],
        "Evaluation suites": [Tune.AgentTrace, Tune.Suite, Tune.Suite.Cases],
        Scores: ~r/^Tune\.Scores?(\.|$)/,
        "Search strategies": ~r/^Tune\.Search\./,
        "Search spaces": ~r/^Tune\.Space(\.|$)/,
        Optimizers: ~r/^Tune\.Optimizers\./,
        Workbench: ~r/^Tune\.UI(\.|$)/,
        Errors: ~r/^Tune\.Error(\.|$)/,
        "Mix tasks": [Mix.Tasks.Tune.Ui]
      ],
      extras: ["README.md" | guide_extras] ++ project_pages,
      groups_for_extras: guide_groups ++ [Project: project_pages]
    ]
  end

  # Add a guide at its listed path to include it in ExDoc.
  defp guide_toc do
    [
      {"API Basics",
       [
         {"Quickstart", "guides/getting_started.md"},
         {"Evaluate a Function", "guides/api/evaluate-a-function.livemd"},
         {"Programs", "guides/programs.md"},
         {"Typed Predictors", "guides/api/typed-predictors.livemd"},
         {"Search API", "guides/optimizers.md"},
         {"Verify a Search", "guides/api/verify-a-search.livemd"},
         {"Artifacts", "guides/artifacts.md"}
       ]},
      {"Elixir Tuning",
       [
         {"Batch Settings", "guides/examples/batch-settings.livemd"},
         {"Axon Learning Rate", "guides/examples/axon-learning-rate.livemd"}
       ]},
      {"Genetic Evolution",
       [
         {"Evolve a Word", "guides/examples/evolve-a-word.livemd"},
         {"Pack a Kit", "guides/examples/pack-a-kit.livemd"},
         {"Delivery Routes", "guides/examples/delivery-routes.livemd"},
         {"Dispatch Policies", "guides/examples/dispatch-policies.livemd"}
       ]},
      {"LLM Tuning",
       [
         {"Ticket Routing", "guides/examples/ticket-routing.livemd"},
         {"QA Prompts", "guides/examples/qa-prompts.livemd"},
         {"Multi-Hop QA", "guides/examples/multi-hop-qa.livemd"},
         {"Risk Policy", "guides/examples/risk-policy.livemd"}
       ]},
      {"Evaluation",
       [
         {"Score Reference", "guides/score_reference.md"},
         {"Replay JSONL", "guides/examples/replay-jsonl.livemd"},
         {"Score Retrieval", "guides/examples/score-retrieval.livemd"}
       ]},
      {"Agentic Eval Suites",
       [
         {"Agent Evaluation and ExUnit", "guides/agent_evaluation.md"},
         {"Build an Eval Suite", "guides/examples/build-an-eval-suite.livemd"},
         {"Score Tool Calls", "guides/examples/score-tool-calls.livemd"},
         {"Score Transcripts", "guides/examples/score-transcripts.livemd"},
         {"Gate a Release", "guides/examples/gate-a-release.livemd"}
       ]},
      {"Integration",
       [
         {"Host Integration", "guides/host_integration.md"},
         {"Deploy a Router", "guides/integration/deploy-a-router.livemd"},
         {"Local Workbench", "guides/ui.md"},
         {"Compatibility", "guides/compatibility.md"}
       ]}
    ]
  end

  defp package do
    [
      licenses: ["Apache-2.0"],
      maintainers: ["Mike Hostetler"],
      links: %{
        "GitHub" => @source_url,
        "Documentation" => "https://hexdocs.pm/tune",
        "Changelog" => "https://hexdocs.pm/tune/changelog.html",
        "Issues" => "#{@source_url}/issues"
      },
      files:
        ~w(lib priv/tune.css mix.exs .formatter.exs README.md LICENSE CHANGELOG.md CONTRIBUTING.md SECURITY.md usage-rules.md guides)
    ]
  end

  def cli, do: [preferred_envs: ["test.examples": :test, "coverage.json": :test]]

  def application do
    [
      extra_applications: [:logger, :crypto]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support", "examples"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps(checks, local) do
    [
      {:req_llm, "~> 1.30"},
      {:llm_db, "~> 2026.11.0 or ~> 2026.12.2"},
      {:zoi, "~> 0.19"},
      {:splode, "~> 0.3"},
      {:phoenix_playground, "~> 0.1.9", optional: true},
      {:plug, "~> 1.20 and >= 1.20.4", optional: true},
      {:nx, "~> 1.0", only: :test},
      {:axon, "~> 0.9", only: :test},
      {:ex_doc, "~> 0.40", only: :dev, runtime: false},
      {:git_hooks, "~> 0.9.0", only: :dev, runtime: false},
      {:git_ops, "~> 2.12.4", only: :dev, runtime: false},
      plumbline(checks, local),
      {:yamerl, "~> 0.10.0", only: checks, runtime: false},
      {:excoveralls, "~> 0.18.5", only: :test},
      {:benchee, "~> 1.5", only: :test},
      {:reach, "~> 2.8", only: checks, runtime: false},
      {:ex_dna, "~> 1.6", only: [:dev, :test], runtime: false},
      {:ex_slop, "~> 0.4.5", only: [:dev, :test], runtime: false},
      {:stream_data, "~> 1.4", only: :test, runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false}
    ]
  end

  defp plumbline(checks, nil),
    do:
      {:plumbline,
       github: "agentjido/plumbline",
       ref: "68235f8edbfad9046805d24e470a85e5557f92fc",
       only: checks,
       runtime: false}

  defp plumbline(checks, path), do: {:plumbline, path: path, only: checks, runtime: false}

  defp coverage_json(args) do
    original = Mix.Project.config()[:test_coverage]
    Mix.ProjectStack.merge_config(test_coverage: [tool: ExCoveralls])

    try do
      Mix.Task.run("coveralls.json", ["--exclude", "plumbline_api" | args])
    after
      Mix.ProjectStack.merge_config(test_coverage: original)
    end
  end

  defp test_without_plumbline(args) do
    paths = Enum.filter(args, &File.exists?(hd(String.split(&1, ":"))))
    args = if paths == [], do: args ++ ["test"], else: args

    files =
      Enum.flat_map(args, fn arg ->
        if Path.expand(arg) in [Path.expand("test"), Path.expand("test/plumbline")] do
          Path.wildcard(Path.join(arg, "**/*_test.exs"))
          |> Enum.reject(
            &(Path.relative_to_cwd(Path.expand(&1)) in ~w(test/plumbline/tune_test.exs test/plumbline/tune/program_test.exs))
          )
        else
          [arg]
        end
      end)

    Mix.Task.run("test", files)
  end

  defp aliases do
    [
      "coverage.json": &coverage_json/1,
      setup: ["deps.get"],
      install_hooks: ["git_hooks.install"],
      "test.examples": ["test --only example"],
      quality: [
        "format --check-formatted",
        "compile --warnings-as-errors",
        "credo --strict",
        "dialyzer"
      ],
      q: ["quality"]
    ]
  end
end
