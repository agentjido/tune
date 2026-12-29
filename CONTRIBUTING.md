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
Run `mix plumbline` with Elixir 1.20. Mix installs Plumbline from Hex
for development and tests.

The selection contract checks both score directions, ties and small gains.
Run `mix plumbline --only behavior` to check it. The separate
`Tune.Checks.VerifiedExport` step uses the production build. It checks
selection and JSON reload with different candidate orders, worker counts
and test scores. Its script lives in `.plumbline.exs`. Run it with
`mix plumbline --only verified_export`.
Both commands work offline after dependency setup.

Keep the approved checks in `.plumbline.exs` and the public API contracts
in `test/plumbline/`. Review a changed contract as a public API change.
Submit any stronger standard for review with its evidence.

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
