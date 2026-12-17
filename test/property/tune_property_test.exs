defmodule Tune.PropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Tune.Artifact
  alias Tune.Space

  property "generic artifact parameters survive canonical JSON round trips" do
    check all(
            params <-
              map_of(
                string(:alphanumeric, min_length: 1, max_length: 16),
                one_of([integer(), boolean(), string(:printable, max_length: 40)]),
                min_length: 1,
                max_length: 8
              ),
            initial_seed: 75,
            max_runs: 100
          ) do
      assert {:ok, artifact} =
               Artifact.new(%{
                 version: 1,
                 target_fingerprint: "test-target",
                 parameters: params,
                 provenance: %{"kind" => "generic"}
               })

      assert {:ok, bytes} = Artifact.encode(artifact)
      assert {:ok, ^artifact} = Artifact.decode(bytes)
      assert {:ok, ^bytes} = Artifact.encode(artifact)
    end
  end

  property "integer search operators preserve a stepped range in both directions" do
    check all(
            start <- integer(-100..100),
            step <- member_of([-5, -2, -1, 1, 2, 5]),
            n <- integer(0..50),
            seed <- integer(1..100_000),
            initial_seed: 76,
            max_runs: 100
          ) do
      range = Range.new(start, start + n * step, step)
      assert {:ok, space} = Space.new(range)
      {left, state} = Space.sample(space, :rand.seed_s(:exsss, seed))
      {right, state} = Space.mutate(space, left, state)
      {child, _state} = Space.crossover(space, left, right, state)

      for value <- [left, right, child] do
        assert value in range
        assert Space.valid?(space, value)
      end
    end
  end
end
