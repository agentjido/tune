defmodule Tune.Checks.VerifiedExport do
  @moduledoc "Verify selection and reload the JSON artifact in the production build."
  @behaviour Plumbline.Plugin

  alias Plumbline.{Check, Command}

  @impl true
  def check, do: Check.new!(:required, "verified_export", equals: 0)

  @impl true
  def command, do: Command.mix(["run", "--no-start", "checks/verified_export.exs"], :prod)
end
