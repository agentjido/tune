---
modules:
  - Tune.Program
---

# Host program callbacks

## Purpose

Protect the callback contract for host programs.

## Obligations

### tune.program.I1 — Validate program declarations and writes

- **scope:** `Tune.Program.signature/1`, `parameters/1`, `replace_parameters/2`
- **must:** Return a callback error for invalid declarations or a program that ignores a parameter write.
- **kind:** functional
- **status:** active
- **test:** [Failure paths](../proofs/program_contract_test.exs) with `mix test --only obligation:tune.program.I1`.
