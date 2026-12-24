unless System.argv() in [[], ["--github"]] do
  Mix.raise("Usage: mix run --no-start checks/assess.exs [--github]")
end

Code.require_file("repository.exs", __DIR__)

alias Plumbline.Assessment
alias Tune.Checks.Repository

assessment = Repository.assess("--github" in System.argv())

for row <- assessment.results do
  IO.puts(
    "#{row.status}  #{row.fact} · #{inspect(row.reason || row.actual)} · expected #{inspect(row.target)}"
  )

  if row.fact == "github.branch_protected",
    do: IO.puts("main · #{row.evidence[:sha] || "unknown revision"}")
end

for {fact, reason} <- assessment.errors,
    do: IO.puts("Could not read #{fact} · #{inspect(reason)}")

met = Enum.count(assessment.results, &(&1.status == :met))
IO.puts("#{met}/#{length(assessment.results)} policy checks met")

unless Assessment.passed?(assessment) do
  [first | _] = Assessment.climb(assessment)
  Mix.raise("Review #{first.id} first.", exit_status: 1)
end
