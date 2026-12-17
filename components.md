# Tune components

These two names form the minimum required by `.plumbline.exs`. The list
covers the public entry point and the interface that host programs implement.

| Component | Owns |
| --- | --- |
| [`Tune`](docs/components/tune.md) | Study construction, evaluation, search and verification. |
| [`Tune.Program`](docs/components/program.md) | Program signatures, named parameters and the execution callback contract. |

Review changes to the matching tests in `test/plumbline/` as public API
changes. Keep private implementation choices outside these contracts.
