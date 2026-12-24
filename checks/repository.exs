Code.require_file("github.exs", __DIR__)

defmodule Tune.Checks.Repository do
  @moduledoc "Run Tune's local standard and optionally check the current main revision."
  alias Plumbline.{Config, Project, Standard}
  alias Tune.Checks.GitHub

  def standard(false), do: Config.load!()
  def standard(true), do: Standard.extend!(standard(false), GitHub.checks())

  def assess(github) do
    Project.assess(standard: standard(github), reader: &GitHub.read/1)
  end
end
