# Release Tune

Tune uses the shared Jido workflows for CI and release. Start a release on
`main` after CI passes. The default run is a preview.

## Set up publishing

Allow GitHub Actions to push the release commit to `main`, create a `v*`
tag, and start the publish run. The shared workflow reads a repository
secret. It cannot use the key in the old `hex-publish` environment or its
tag restrictions.

Use a Hex key with `publish:tune` and `api:read`. Enter it at the GitHub CLI
prompt in your terminal.

```sh
gh secret set HEX_API_KEY -R agentjido/tune
```

## Preview and publish

Run the preview. It checks dependencies, runs Plumbline, builds the docs,
and checks the Hex package. Review the proposed version and changelog.

```sh
gh workflow run release.yml -R agentjido/tune --ref main -f dry_run=true
```

After approval, start the release.

```sh
gh workflow run release.yml -R agentjido/tune --ref main -f dry_run=false
```

GitOps updates the version, changelog, example links, and Tune requirements
in the README, guides, and Livebooks. The workflow
pushes the commit and tag together, then starts `publish` on `main` for
that tag. It publishes the package and docs to Hex and creates the GitHub
release when the version is public.

## Recover an interrupted release

Check [Hex](https://hex.pm/packages/tune) before you retry. If Hex requests
approval, review and approve the pending release there. Check
[HexDocs](https://hexdocs.pm/tune/) and the GitHub release after publication.
If only the GitHub release is missing, create it from the existing tag.

If the tag exists and Hex has no public or pending release for it, fix the
failure and run **Release** on `main` with `operation=publish`, the existing
`tag_name`, and `dry_run=false`. Leave `hex_dry_run` off to publish.
