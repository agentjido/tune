if Code.ensure_loaded?(Plumbline) and function_exported?(Plumbline, :assess, 2) do
  defmodule Tune.StandardTest do
    use ExUnit.Case, async: true

    alias Plumbline.Assessment

    test "the local standard enforces coverage, type checks, behavior and API contracts" do
      standard = Plumbline.Config.load!()
      checks = Map.new(standard.checks, &{&1.fact, &1})
      assert checks["coverage"].rule == %{min: 93}

      for key <-
            ~w(compile format test credo dialyzer verified_export public_api.changed public_api.missing
                     test_suite.replay test_suite.program test_suite.selection test_suite.selection_cases) do
        assert checks[key].required
      end

      focused = Plumbline.Config.focus!(standard, "coverage")
      assessment = Plumbline.assess(focused, %{"test" => 0, "coverage" => 92.99})
      assert [%{fact: "coverage", gap: 0.01}] = Assessment.climb(assessment)
      refute Assessment.passed?(assessment)
      assert Assessment.passed?(Plumbline.assess(focused, %{"test" => 0, "coverage" => 93}))
    end
  end
end
