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
end
