---
modules:
  - Tune
---

# Saved evaluation

## Purpose

Keep saved evaluations independent of live providers.

## Obligations

### tune.replay.I1 — Independent metrics on saved responses

- **scope:** `Tune.replay/1`, `Tune.evaluate/1`
- **must:** Keep the successful score and the failed metric's error on the same observation without a target call.
- **kind:** functional
- **status:** active
- **test:** [Saved evaluation](../proofs/replay_contract_test.exs) with `mix test --only obligation:tune.replay.I1`.
