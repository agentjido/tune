# Assess Tune and its GitHub repository

On 22 December 2026, Tune passed all 19 local checks. GitHub ran both
test jobs and the Plumbline job successfully on [main at c00a566](https://github.com/agentjido/tune/actions/runs/50891561390).
The branch had no protection. GitHub did not require the jobs to pass
before merge. The combined assessment returned exit code 1.

## Repeat the check

Use Elixir 1.20 and OTP 29 from the Tune root. This trial needs a local
Plumbline checkout with `Plumbline.Plugins.GitHub` and `Plumbline.Plugin.Source`. The default Hex dependency
can run the ladder. It does not include the assessment API.

```sh
(
  set -e
  export TUNE_PLUMBLINE_PATH=../plumbline
  mix deps.get --check-locked
  base=$(mktemp)
  trap 'rm -f "$base"' EXIT
  git show origin/main:test/plumbline/standard.lock > "$base"
  export PLUMBLINE_BASE_LOCK="$base"
  mix plumbline.ci
  mix plumbline
  mix plumbline.climb
  mix run --no-start checks/assess.exs
  mix run --no-start checks/assess.exs --github
)
```

Only the last command queries repository settings. It uses the signed-in
GitHub CLI to read `agentjido/tune`. It makes no changes. The [script](../../checks/assess.exs)
reads the last matching local report. It stops if the inputs changed.
Run `mix plumbline` again to refresh the evidence. Use the same dependency
and Mix environment for both commands.

For this run, `PLUMBLINE_BASE_LOCK` pointed to an independent copy of
[`test/plumbline/standard.lock`](../../test/plumbline/standard.lock) from
`origin/main`. The local changes were based on `b9837a6`. The remote
checks used `c00a566`. They did not test the local edits.

## Read the result

The [standard](../../checks/repository.exs) uses eight assertions to
summarize the 19 native checks. Each level includes the preceding levels.
The lock sets the coverage floor. A failure in an independent check,
such as an API contract, also stops the run.

| Local level | Result |
| --- | --- |
| Build | No warnings or compile cycles |
| Readable | No Credo findings |
| Tested | 6,066 of 6,468 lines covered (93.78%) against a 93% floor |
| Documented | 100% documentation and spec coverage |
| Type checked | No Dialyzer errors |

The lock protected Type checked, API and Behavior. The climb found no
local repairs. The local policy passed all eight assertions.

To inspect each measurement, run
`mix plumbline.tune --agent --through type_checked`. It reports tests and
coverage separately. All 21 objectives passed with no policy changes.
In a separate in-memory replay, a 94% floor left a 0.22 percentage point
gap. The measured level fell to Readable. The project lock stayed at 93%.

In a disposable copy, changing the return type of `Tune.new/2` to
`integer()` failed both the API contract and Dialyzer. Plumbline put
the API diff first. A separate wrong return type on a private function
failed Dialyzer alone. In both cases, CI rejected the change and the
measured level fell to Documented. Restoring the original source returned
the copy to Type checked and all eight local assertions passed. The clean
copy measured 93.72% coverage. Both measurements cleared the 93% floor.

The [GitHub reader](../../checks/github.exs) calls Plumbline's GitHub plugin
for the branch, commit and Actions defaults. Tune supplies a read-only
`gh api` function. It also reads active rules, classic protection and the
jobs for that commit. `Source.combine/1` joins the readings and errors.
The [repository standard](../../checks/repository.exs) checks all the
facts in one assessment. These scripts stay outside the production build.
Five of 12 assertions passed. The default Actions token had read access.
Actions could not approve pull requests. All three jobs below passed.

| Job on main | Result | Required before merge |
| --- | --- | --- |
| CI / Test / 27 - 1.18.4 | Passed | No |
| CI / Test / 29 - 1.20.4 | Passed | No |
| Plumbline standard | Passed | No |

The other four gaps were the branch protection flag, required pull
requests and explicit rules to block force pushes and deletion. These
are related settings on one branch. The check made no push or deletion
attempt. The combined result was 13 of 20 assertions met. An unreadable
setting stays unknown and prevents a pass.

## Before enabling protection

The [release workflow](../../.github/workflows/release.yml) calls a
[shared workflow that pushes a commit and tag together](https://github.com/agentjido/github-actions/blob/fa16d77ff51210b52c1c283e96875eb9d5ca668c/.github/workflows/jido-release.yml#L760-L768).
Test a release path that uses a pull request before requiring one on
`main`. The current direct push could fail under that rule.

The [shared CI summary](https://github.com/agentjido/github-actions/blob/fa16d77ff51210b52c1c283e96875eb9d5ca668c/.github/workflows/jido-ci.yml#L377-L408)
can succeed when a test job fails. This policy checks the actual jobs
from the GitHub Actions app. Update the job names when the
[test matrix](../../.github/workflows/ci.yml) changes. The
[offline tests](../../test/tune/repository_policy_test.exs) cover failed,
missing and stale evidence.

## Build checks

With the built-in sources on Elixir 1.20.5, the candidate passed 479 tests
and properties. The focused run passed all 32 repository, paired release
and agent evidence tests. Plumbline CI passed both performance tests.
The default Hex dependency passed 465 tests and properties. The production
build excluded Plumbline and both assessment modules. The tests use
scripted responses.

Fresh builds also passed 465 tests on Elixir 1.18.4 with OTP 27 and 477
on Elixir 1.20.4 with OTP 29. The older build excluded Plumbline.
ExCoveralls and Doctor emitted dependency warnings in the build matrix.
Hex reported an existing advisory for Plug 1.20.6 during dependency
resolution. This trial left that version unchanged.
