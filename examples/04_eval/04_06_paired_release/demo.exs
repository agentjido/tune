{:ok, result} = Tune.Examples.ReleaseGate.run()
comparison = result.comparison
route = comparison.metrics.route

IO.puts(
  "Mean routing change #{route.delta} across #{route.paired_count}/#{length(comparison.case_ids)} pairs"
)

IO.puts("Critical case #{comparison.rows["critical"].metrics.route.status}")
IO.puts("Release decision #{result.decision}")

if Tune.Examples.Support.PairedEvidence.plumbline?() do
  [%{id: id, actual: score, target: %{equals: target}}] =
    Plumbline.Assessment.climb(result.assessment)

  IO.puts("Plumbline held #{id}. Score #{score}, required #{target}.")
else
  IO.puts("Using the plain Elixir rule. Set TUNE_PLUMBLINE_PATH to run the Plumbline policy.")
end
