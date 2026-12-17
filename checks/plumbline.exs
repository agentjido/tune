defmodule Tune.Checks.VerifiedExport do
  @moduledoc false
  @behaviour Plumbline.Plugin

  alias Plumbline.Contract.{Context, Spec}

  @script "checks/verified_export.exs"

  @impl true
  @spec plan(Context.t(), keyword()) :: {:ok, Spec.t()}
  def plan(_context, []) do
    {:ok,
     %Spec{
       args: ["run", "--no-start", @script],
       env: [{"MIX_ENV", "prod"}],
       description: "Verify selection and reload the JSON artifact in the production build.",
       inputs: [glob: "checks/**/*.exs"],
       settings: %{script: Plumbline.Digest.files([@script])}
     }}
  end
end
