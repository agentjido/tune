# Kiln CI

The `Kiln / CI` commit status shows the result of a private Kiln job.
During the pilot, Kiln accepts non-forced pushes by the approved account
to `main` and `kiln/verify-ci`. The job checks the exact source commit.
Keep GitHub-hosted checks enabled for pull requests and forks.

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
