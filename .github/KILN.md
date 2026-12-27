# Kiln CI

This review branch describes the proposed Kiln check. Keep the existing
GitHub-hosted checks enabled during the pilot. The commands below reproduce
the test sequence without access to the controller.

The worker checks formatting, compiles with warnings as errors and runs
the test suite on Elixir 1.20 and OTP 29. To repeat the checks locally,
run these commands from the repository root.

```sh
export MIX_ENV=test
mix deps.get --check-locked
mix format --check-formatted
mix compile --warnings-as-errors
mix test --seed 0
```

A pull request or fork cannot select this worker. Keep the hosted test
matrix and Plumbline checks enabled.
