Code.require_file("checks/plumbline.exs", __DIR__)

[
  :plumbline_default,
  :unused_deps,
  :xref,
  :credo,
  :plumbline_credo,
  :ex_dna,
  :reach,
  :dialyzer,
  :doctor,
  :package_rules,
  :examples,
  Plumbline.Plugins.Mix.Test.coverage(93),
  Tune.Checks.VerifiedExport,
  public_api: [modules: [Tune, Tune.Program]],
  inventory: [components: ["Tune", "Tune.Program"]],
  test_suite: [
    replay: [tags: [obligation: "tune.replay.I1"]],
    program: [tags: [obligation: "tune.program.I1"]],
    selection: [tags: [obligation: "tune.selection.I1"], min: 3],
    selection_cases: [
      file: "test/plumbline/behavior/selection_test.exs",
      scenarios: %{"permutations" => 1, "small_changes" => 1, "cancellation" => 1}
    ]
  ]
]
