Code.require_file("checks/plumbline.exs", __DIR__)

[
  {:jido, coverage: 93},
  :plumbline_credo,
  :ex_dna,
  {:inventory, only: [:components, :load, :bench]},
  Tune.Checks.Components,
  {:behavior, requirements: ["tune.replay.I1", "tune.program.I1", "tune.selection.I1"]},
  {:test_suite,
   selection: [
     file: "test/plumbline/behavior/selection_test.exs",
     scenarios: %{"permutations" => 1, "small_changes" => 1, "cancellation" => 1}
   ]},
  Tune.Checks.VerifiedExport
]
