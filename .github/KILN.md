# Tune runner benchmark

Only approved first-attempt pushes by the maintainer on kiln/verify-ci
use the repository worker. PRs, merge groups and reruns use hosted runners.
The shared workflow and the Plumbline job use the same run label.
The worker has GitHub connector access. Treat all code as trusted.
Keep the signed hook paused outside the controlled benchmark.
Review the commit and enroll its SHA in Kiln before each push.
The eight commits have identical trees. Each pair measures one cold
local cache and a subsequent wake from sleep with that cache retained.
