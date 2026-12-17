[
  layers: [
    ui: ["Tune.UI", "Tune.UI.*"],
    core: ["Tune", "Tune.Program", "Tune.Evaluation", "Tune.Study", "Tune.Predictor"],
    spaces: ["Tune.Space", "Tune.Space.*"],
    adapters: ["Tune.Adapter", "Tune.Adapter.*"],
    scoring: ["Tune.Score", "Tune.Score.*", "Tune.Scores.*"],
    optimizers: ["Tune.Optimizers.*"]
  ],
  deps: [
    forbidden: [
      {:core, :ui},
      {:spaces, :ui},
      {:adapters, :ui},
      {:scoring, :ui},
      {:optimizers, :ui},
      {:spaces, :optimizers},
      {:adapters, :optimizers}
    ]
  ]
]
