# Tune.Program

A host program supplies `signature/1`, `parameters/1`, `put_parameters/2`
and `call/3`. Tune validates the declarations and checks replacements.
The host defines the program logic and returns the updated execution state.

Parameter names are strings. A replacement must keep the original kind
and schema. A callback that silently ignores a write violates this contract.

- [Behaviour](../../lib/tune/program.ex)
- [Public declarations](../../test/plumbline/tune/program_test.exs)
- [Callback obligation](../../test/contracts/tune/program.obligations.md)
