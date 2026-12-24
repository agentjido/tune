defmodule Tune.Checks.VerifiedExport do
  @moduledoc false
  @behaviour Plumbline.Plugin

  alias Plumbline.{Check, Command}

  @impl true
  def check, do: Check.new!(:required, "verified_export", equals: 0)

  @impl true
  def command, do: Command.mix(["run", "--no-start", "checks/verified_export.exs"], :prod)
end

defmodule Tune.Checks.Components do
  @moduledoc false
  @behaviour Plumbline.Plugin

  alias Plumbline.{Check, Plugin}

  @required ["Tune", "Tune.Program"]
  @fact "components.required"

  @impl true
  def check, do: Check.new!(:required, @fact, max: 0)

  @impl true
  def observe([@fact], _opts) do
    case File.read("components.md") do
      {:ok, text} ->
        listed = Regex.scan(~r/^\|\h*\[`?([^`\]]+)`?\]\(/m, text, capture: :all_but_first)
        missing = @required -- List.flatten(listed)
        lines = Enum.map(missing, &"Add #{&1} to components.md.")
        {%{@fact => length(missing)}, evidence: %{@fact => %{findings: lines}}}

      {:error, reason} ->
        Plugin.result([@fact], {:error, reason})
    end
  end
end
