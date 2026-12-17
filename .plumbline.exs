Code.require_file("checks/plumbline.exs", __DIR__)

[
  plugins: [Tune.Checks.VerifiedExport],
  package_rules: true,
  plumbline_credo: [packages: [ex_slop: true]],
  ex_dna: true,
  covenant: true,
  reach: true,
  api: [enabled: true, required: ["Tune", "Tune.Program"]],
  examples: true,
  usage_rules: true,
  components: [enabled: true, required: ["Tune", "Tune.Program"]],
  obligations: [
    enabled: true,
    required: ["tune.replay.I1", "tune.program.I1", "tune.selection.I1"]
  ],
  performance: true
]
