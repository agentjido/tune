alias Tune.Examples.AgentEvidence

IO.puts(JSON.encode!(AgentEvidence.benchmark()))

{:ok, replay} = AgentEvidence.replay()
true = replay.forward.passed
false = replay.reverse.passed
1 = replay.deleted.incomplete
{:ok, %{decision: :recommend}} = AgentEvidence.run()
{:ok, %{decision: :hold}} = AgentEvidence.run(evaluations: 1)

IO.puts(
  "T-1 answers tied. Required lookup improved by #{replay.forward.metrics["completed"].mean}."
)

IO.puts("Recommend the verified candidate. Hold the interrupted run.")

pilot = AgentEvidence.Pilot.run()
:gepa = pilot.preferred
false = pilot.grid.passed
true = pilot.gepa.passed
IO.puts(JSON.encode!(pilot))
