# Tune CI review

On `kiln/verify-ci`, a trusted push runs the Tune tests on a repository-scoped
ephemeral Kiln runner. The test job uses Elixir 1.20 and OTP 29. Pull requests,
merge queues and the Plumbline check use GitHub-hosted runners. This branch
temporarily replaces the shared CI matrix for the runner test only.

The first run starts with an empty Tune build cache. Check the number of
cached BEAM files in the worker step and the runner ID in the job log.

The second push checks cache reuse after suspension with the same lock file and test seed.
