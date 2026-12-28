defmodule Tune.Contracts.DocumentationDependenciesTest do
  use ExUnit.Case, async: true

  @tuple ~r/\{\s*:(\w+)\s*,\s*"([^"]+)"\s*[,}]/

  test "README, guide and Livebook dependency requirements match mix.exs" do
    requirements =
      for dep <- Mix.Project.config()[:deps], is_binary(elem(dep, 1)), into: %{} do
        {Atom.to_string(elem(dep, 0)), elem(dep, 1)}
      end

    files = ["README.md" | Path.wildcard("guides/**/*.{md,livemd}")]

    mismatches =
      for file <- files,
          text = File.read!(file),
          [{offset, _}, name, version] <- Regex.scan(@tuple, text, return: :index),
          package = :binary.part(text, name),
          package != "tune",
          requirement = :binary.part(text, version),
          match?({:ok, _}, Version.parse_requirement(requirement)),
          expected = Map.get(requirements, package, "undeclared"),
          requirement != expected do
        number = 1 + length(:binary.matches(binary_part(text, 0, offset), "\n"))
        "#{file}:#{number}: :#{package} requires #{requirement}, mix.exs: #{expected}"
      end

    assert mismatches == [], Enum.join(mismatches, "\n")
  end

  test "a release rewrites every Tune version in the README" do
    current = Mix.Project.config()[:version]
    parsed = Version.parse!(current)
    next = to_string(%{parsed | minor: parsed.minor + 1, patch: 0})
    managed = Config.Reader.read!("config/config.exs", env: :dev)[:git_ops][:managed_files]

    rewritten =
      for {"README.md", find, replace} <- managed, reduce: File.read!("README.md") do
        text ->
          assert String.contains?(text, find.(current)),
                 "README.md has no #{inspect(find.(current))}, so the release would skip it"

          String.replace(text, find.(current), replace.(next))
      end

    refute String.contains?(rewritten, current)
    assert String.contains?(rewritten, "https://hexdocs.pm/tune/#{next}/getting_started.html")
    assert String.contains?(rewritten, "Tune #{next} is a pre-1.0 beta")
    assert String.contains?(rewritten, ~s({:tune, "~> #{next}"}))
    assert String.contains?(rewritten, "tree/v#{next}/examples")
  end
end
