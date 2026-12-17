import Config

if config_env() == :dev do
  example_link = &"https://github.com/agentjido/tune/tree/v#{&1}/examples"
  requirement = &~s({:tune, "~> #{&1}")

  install_files =
    ~w(README.md guides/getting_started.md guides/ui.md) ++ Path.wildcard("guides/**/*.livemd")

  config :git_hooks,
    auto_install: false,
    hooks: [
      commit_msg: [
        tasks: [{:cmd, "mix git_ops.check_message", include_hook_args: true}]
      ]
    ]

  config :git_ops,
    mix_project: Tune.MixProject,
    repository_url: "https://github.com/agentjido/tune",
    version_tag_prefix: "v",
    managed_files:
      [
        {"mix.exs", :mix},
        {"README.md", example_link, example_link},
        {"guides/compatibility.md", example_link, example_link}
      ] ++ Enum.map(install_files, &{&1, requirement, requirement}),
    types: [docs: [header: "Documentation"], style: [hidden?: true]]
end

if config_env() in [:dev, :test] do
  config :covenant,
    root: ".",
    contracts_dir: "test/contracts",
    test_paths: ["test/contracts/proofs"]
end
