alias Tune.Examples.AgentEvidence

IO.puts(JSON.encode!(AgentEvidence.benchmark()))

{:ok, replay} = AgentEvidence.replay()
true = replay.forward.passed
false = replay.reverse.passed
1 = replay.deleted.incomplete
{:ok, %{decision: :recommend} = candidate} = AgentEvidence.run()
{:ok, %{decision: :hold}} = AgentEvidence.run(evaluations: 1)

IO.puts(
  "T-1 answers tied. Required lookup improved by #{replay.forward.metrics["completed"].mean}."
)

IO.puts("Recommend the verified candidate. Hold the interrupted run.")

pilot = AgentEvidence.Pilot.run()
:gepa = pilot.preferred
false = pilot.grid.passed
true = pilot.gepa.passed

if Tune.Examples.Support.PairedEvidence.plumbline?() do
  true = Plumbline.Assessment.passed?(candidate.assessment)
  limited = AgentEvidence.Pilot.assess(pilot.gepa, 60)
  [%{id: "pilot.calls", actual: calls, gap: gap}] = Plumbline.Assessment.climb(limited)
  true = Plumbline.Assessment.passed?(AgentEvidence.Pilot.assess(pilot.gepa, 75))

  IO.puts(
    "Plumbline counted #{calls} tool attempts. A limit of 60 is #{gap} short. A limit of 75 passes."
  )
else
  IO.puts("Using the plain Elixir rule. Set TUNE_PLUMBLINE_PATH to run the Plumbline policy.")
end

IO.puts(JSON.encode!(pilot))
