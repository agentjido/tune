alias Tune.Examples.ReleaseEvidence

{:ok, result} = ReleaseEvidence.run()

for {stage, results} <- [development: result.development, holdout: result.holdout],
    {rule, scored} <- Enum.sort(results) do
  IO.puts(
    JSON.encode!(%{
      stage: stage,
      rule: rule,
      expected: scored.expected,
      actual: scored.actual,
      false_approvals: scored.false_approvals,
      false_blocks: scored.false_blocks
    })
  )
end

%{green_ci: green, candidate_bound: bound} = result.replay
["A", "B", "D"] = green.false_approvals
[] = bound.false_approvals ++ bound.false_blocks
true = result.paired.passed and result.paired.paired == 5
{:error, :rule_changed} = ReleaseEvidence.run(holdout_rule: ReleaseEvidence.rules().any_commit)

{:ok, [_, _, c]} = ReleaseEvidence.cases("development")
moved = ReleaseEvidence.retarget(c, String.duplicate("e", 40))
rule = ReleaseEvidence.rules().candidate_bound
%{decision: "accept"} = ReleaseEvidence.decide(rule, c.input)
%{decision: "hold", reason: "stale_check"} = ReleaseEvidence.decide(rule, moved.input)

IO.puts("Frozen rule #{String.slice(result.frozen.digest, 0, 12)} scored D and E.")
IO.puts("Green CI alone approved A, B and D. The candidate-bound rule matched all five.")
IO.puts("Moving C to a new commit turns its old check into stale evidence.")
