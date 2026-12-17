[
  %Plumbline.Standard.Requirement{
    id: "tune.selection.I1",
    boundary: "Tune.verify/1 and Tune.dump_verified/1",
    must: "Use the same validation ranking for comparison, selection and export.",
    cases: %{
      "permutations" => "Equal score multisets keep the baseline in every order and direction.",
      "small_changes" => "Keep genuine improvements and reject losses without rounding scores.",
      "cancellation" => "A small gain between opposite large scores still counts."
    }
  }
]
