# Tune

Callers build a study, then run it with `evaluate/2`, `tune/1`,
`compare/3` or `verify/1`. A saved response already contains the output.
A local metric can score that output without dispatching a target call.

The host supplies data, credentials and runtime options. Tune records
observations and score errors. Consumers decide whether to deploy a result.

- [Entry point](../../lib/tune.ex)
- [Public declarations](../../test/plumbline/tune_test.exs)
- [Replay obligation](../../test/contracts/tune/replay.obligations.md)
