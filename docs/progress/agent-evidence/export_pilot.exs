alias Tune.Examples.AgentEvidence.Pilot

[dir] = System.argv()
search = Pilot.search()
:gepa = search.preferred

digests =
  for strategy <- [:grid, :gepa], into: %{} do
    json = Map.fetch!(search, strategy).json
    File.write!(Path.join(dir, "#{strategy}.json"), json, [:exclusive])
    {strategy, Base.encode16(:crypto.hash(:sha256, json))}
  end

manifest = %{
  original_revision: 1,
  model: "openai:gpt-5-mini",
  cases_and_scores: Pilot.manifest(),
  candidate: search.preferred,
  validation: Map.new(search.validation),
  test: %{grid: search.grid.test, gepa: search.gepa.test},
  artifacts: digests
}

File.write!(Path.join(dir, "manifest.json"), JSON.encode!(manifest), [:exclusive])
