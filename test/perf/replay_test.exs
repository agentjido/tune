defmodule Tune.Perf.ReplayTest do
  use ExUnit.Case, async: false

  @tag :load
  test "four concurrent replays keep every case and score without model calls" do
    study = study(1_000)

    tasks = for _ <- 1..4, do: Task.async(fn -> Tune.evaluate(study) end)
    results = Task.await_many(tasks, 30_000)

    for result <- results do
      check_replay(result, 1_000)
    end
  end

  @tag :bench
  test "the median of five warm 500-row replays is under 50 milliseconds" do
    study = study(500)
    check_replay(Tune.evaluate(study), 500)

    suite =
      Benchee.run(
        %{"replay" => fn -> Tune.evaluate(study) end},
        warmup: 0.2,
        time: 2,
        max_sample_size: 5,
        after_each: &check_replay(&1, 500),
        formatters: [],
        print: [configuration: false, benchmarking: false, fast_warning: false]
      )

    [scenario] = suite.scenarios
    stats = scenario.run_time_data.statistics
    assert stats.sample_size == 5
    median_ms = stats.median / 1_000_000
    IO.puts("500-row replay median #{median_ms} ms across #{stats.sample_size} samples")
    assert median_ms < 50
  end

  defp study(count) do
    rows =
      for i <- 1..count, do: %{id: Integer.to_string(i), input: i, output: rem(i, 2), expected: 1}

    rows
    |> Tune.replay()
    |> Tune.score(:exact, fn row, output -> if row.expected == output, do: 1, else: 0 end)
    |> Tune.limit(model_calls: 0, concurrency: 2)
  end

  defp check_replay(result, count) do
    assert {:ok, report} = result
    assert report.complete?
    assert report.calls == %{}
    assert %{count: ^count, mean: 0.5} = Tune.Evaluation.summary(report, :exact)
    expected = for i <- 1..count, do: {Integer.to_string(i), rem(i, 2)}
    assert Enum.map(report.observations, &{&1.id, &1.scores.exact}) == expected
  end
end
