# Tune verification and search checks

[Roadmap](../plans/2026-12-13-tune-verification-and-search.md)

At eb54492, a two-value grid selected 1 on the validation row. Reusing that
row for the test produced a +1 change. An independent case gave −1.
Both comparisons said complete. A callback with GEPA returned an unsupported
target error. These were local runs with no model requests.

## V1

The first full run found five failures in lesson 04_06. Its validation ticket
was also in the holdout. A separate invoice input fixes the lesson and keeps
all five release checks. All 12 focused checks passed. The scripted predictor
spent three target calls across validation and test. A limit of two blocked
test execution. A live grid winner now rejects the reused input. Saved
artifacts omit input hashes, so they need a host check for data separation.

## V2

All ten existing reflective tests passed. Nine verification and host tests
passed. A scripted proposal changed the lookup score from zero to one.
The proposal contained the selected feedback. The tests rejected exposure
of private inputs, output, other feedback and target fields. A fresh host
kept its own private field when it loaded the learned instruction.
