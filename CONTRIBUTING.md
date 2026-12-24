# Contributing

Run these checks from a Tune checkout.

```sh
mix deps.get
mix test
mix quality
mix docs --warnings-as-errors
```

The default tests use scripted responses. For a change to an example, run
`mix test.examples`. Add a test for changes to public behavior. Include the
commands and results in the pull request. Follow the design rules in
`AGENTS.md`.

CI runs Elixir 1.18.4 with OTP 27 and Elixir 1.20.4 with OTP 29.
Use Elixir 1.20 and the default Mix environment for the full standard.
Plumbline starts ExUnit in the test environment. Setting `MIX_ENV=test`
for the entire assessment also puts examples and test helpers in the
package documentation checks. Mix pins the Plumbline 1.0 candidate
to a Git revision in development and test. To check a sibling checkout
instead, set `TUNE_PLUMBLINE_PATH=../plumbline` before the command.

```sh
mix deps.get --check-locked
MIX_ENV=dev mix plumbline
MIX_ENV=dev mix plumbline.climb --agent --limit 1
```

The exit status of `mix plumbline` determines whether the standard passes.
The climb command shows the next gap. Elixir 1.18 runs the ordinary tests
without the two Plumbline API contracts.

The selection contract checks both score directions, ties and small gains.
Run `mix plumbline --only test_suite` to check it. The separate
`Tune.Checks.VerifiedExport` step uses the production build. It checks
selection and JSON reload with different candidate orders, worker counts
and test scores. Run it with
`MIX_ENV=prod mix run --no-start checks/verified_export.exs`.
Both commands work offline after dependency setup.

Review changes to [.plumbline.exs](.plumbline.exs) and the
API declarations for [Tune](test/plumbline/tune_test.exs) and
[Tune.Program](test/plumbline/tune/program_test.exs) with the code. The coverage floor is
93%. The test suites require the replay, program and selection obligations
and all three selection scenarios. Plumbline 1.0 reads these declarations
directly. It no longer compares a separate standard lock with the base commit.

Run `mix run --no-start checks/assess.exs` for a fresh local assessment.
Append `--github` to include read-only checks of the current main revision,
branch rules, required jobs and Actions permissions. This requires a signed-in
GitHub CLI. The job results and branch requirements each cover all three
configured jobs.

Use a versioned sample to reproduce issues with artifacts. Replace
credentials, private prompts, and user data with sample values.

## Commits and changelog

Use Conventional Commit messages such as `fix(runtime): record token usage`
or `docs(guides): add an evaluation example`. Use `feat` for additions to
the public API and `!` or a `BREAKING CHANGE` footer for breaking changes.
If you squash a pull request, use a
Conventional Commit subject for the squash commit.

Run `mix install_hooks` from the primary checkout to enable the optional
local commit-message check. GitOps generates `CHANGELOG.md` from commit
messages during release preparation. Describe user-facing changes in each message.

Maintainers can use the [release procedure](https://github.com/agentjido/tune/blob/main/docs/releasing.md)
to verify a release commit, publish to Hex, and check the published package.
