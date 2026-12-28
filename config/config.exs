import Config

if config_env() == :dev do
  example_link = &"https://github.com/agentjido/tune/tree/v#{&1}/examples"
  requirement = &~s({:tune, "~> #{&1}")
  docs_link = &"https://hexdocs.pm/tune/#{&1}/"
  release_name = &"Tune #{&1}"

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
        {"README.md", docs_link, docs_link},
        {"README.md", release_name, release_name},
        {"guides/compatibility.md", example_link, example_link}
      ] ++ Enum.map(install_files, &{&1, requirement, requirement}),
    types: [docs: [header: "Documentation"], style: [hidden?: true]]
end
