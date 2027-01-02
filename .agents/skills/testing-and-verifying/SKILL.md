---
name: testing-and-verifying
description: Decides what to test and verify for a change in OpenSky and how to run it
  cheaply - picking the test plan from the diff, the quick rerun and package loops, compile
  checks across targets, real-data and render verification, and what to report. Use before
  running any test, build check, or verification, and before pushing.
---

# Testing and verifying

No automatic step runs the tests or builds locally. CI runs the whole unit plan on every
push to a pull request, draft included, so the local job is the quick evidence for the
change at hand, and the commit's `Tests:` section records it. Aim for evidence proportional
to risk: enough that you would bet the change works, no more.
The mechanics behind every command below are in `docs/opensky/testing.md`.

## One build per batch of edits

Every build or test run costs minutes of wall time on this machine. So do not build after
each file. Make every edit the
change needs, then run one check, read the result, fix everything it reports, and run again.
A session that builds after each edit spends its whole time waiting. This holds for a compile
check too, and for docs, skill, and issue edits: finish them all before the first build. Then
start the `Quick` plan and `make check` together in the background, fix all they report in one
pass, and run the slow suites only after that passes.

The machine is never idle: other sessions build all the time. A result under load is the real
case. Do not ask for a rerun on an idle machine, and do not excuse a wrong result with load.
Load may slow loading, but it must never change what loads or in what order; such a
difference is a bug.

## Pick what to run from the diff

Start from `git diff --stat main...` and ask what could break, including code the diff did
not touch but that calls into it. Reasonable defaults, not rules:

| Change | Evidence |
| --- | --- |
| Docs, skills, Markdown only | `make check` |
| Makefile or `tools/` script | `make check`, then run the changed target or script once |
| Parser | New or updated synthetic-fixture tests, `make test-package T='OpenSkyFormatsESMTests/Suite'`, then `make test` |
| Math routine | New or updated tests, `make test-package T='Target/Suite'` for the suites that cover it |
| Engine logic in one subsystem | `make test` narrowed with `T=` to its test targets while iterating, then `make test` |
| Shared types, `ShaderTypes.h`, project or `src/config/` files, file moves between `OpenSky/` and a package module | `make build-app`, `make build-cli`, or `make build-tests` for the products the change reaches, then `make test` |
| Rendering or shaders | `make test PLAN=GPU`, plus an offscreen render the user can look at (`probing-real-game-data` skill); a green build does not prove a triangle appeared |
| Behavior that only shows on the real install | `make test PLAN=RealData T='Class/method()'`, one run per affected test |
| App UI | `make build-app`; `make test PLAN=UITests T='Suite/test()'` only for a UI test you added or whose control path changed (UI tests, below) |
| A refactor that must not change behaviour | `make tour-record` on the base, then `make tour-check` on the branch, both on a Release build (`docs/opensky/tools/acceptance-record.md`, Tour check) |
| A performance claim or a per-frame loop to speed up | `make profile` before and after, Release build (`docs/opensky/testing.md`, Profiling); one issue per finding |
| Milestone acceptance | `make test PLAN=RealDataAll`, `make test PLAN=UITests`, and the acceptance record (format in `docs/opensky/tools/acceptance-record.md`) in the closing PR. A milestone about load or frame time adds `make sample-launch` on the installed Release app |

The whole unit plan (`make test PLAN=UnitTests`) and the sanitizers run in CI: the
unit plan on every push, the sanitizers and `make lint-index` weekly. Do not run the unit plan
or the sanitizers locally before a push; push and run `make ci-wait`, which waits for the
run and prints what failed. While it waits, start the next issue in its own worktree in this
session, and return to the PR when the run ends.

CI also checks that 80% of the branch's changed lines ran in a test, and this check fails
more runs than failing tests do. So before the push that should merge a change under
`src/Sources/`, run the test targets that cover the change with `COVERAGE=1`, for example
`make test T='OpenSkyMagicTests,OpenSkyMagicAdaptersTests' COVERAGE=1`, and add tests for
the lines it lists. Name every target that covers the change: a line only a target outside
`T` runs is listed too.

Find the suites for a file with `grep -rl 'TypeName' src/Tests`. Suite names follow the type
under test (`BSAArchive` is covered by `BSAArchiveTests`).

The plans live in `src/config/TestPlans/`, and a plan builds only the bundles it lists, so a
smaller plan runs sooner:

| Plan | Bundles |
| --- | --- |
| `Quick` (the default) | every package test target, without the `.slow` and `.gpu` tests |
| `GPU` | every unit target, only the `.gpu` tests |
| `UnitTests` | everything; CI runs it on every push |
| `UITests` | `OpenSkyUITests` alone |
| `RealData`, `RealDataAll` | the `.smoke` real-data suites, or the whole real-data bundle |
| `Perf` | the real-data bundle, only the `.perf` tests, built optimized |
| `Sanitizers` | the unit targets under one sanitizer, `SAN=thread` or `SAN=address`; weekly in CI |
| `AgentControl` | `OpenSkyAgentControlTests`; `make build-app` and `make build-cli` build through it |

No plan puts the UI bundle beside an app-hosted one, because the two deadlock (gate:
`tools/lint/test-plans.sh`, `docs/opensky/tools/test-runs.md`).

A behavior change without a test that would have failed before it is unverified: write the
test first, watch it fail, then fix.

Check a tool's output by running the tool itself and reading what it wrote, not with a side
script that calls its internals: the point is to check the real pipeline. Treat each item of
an issue as a claim to check against the current code and data; issue checklists go stale.

## Run it cheaply

Before the first build of a change, run `tools/opensky-lint.sh`. In about a second it warns about
mistakes that cost a build: a missing import, a member that does not exist or is private, a
type that lacks what its protocol asks for, and a public declaration with an internal type.
`tools/opensky-lint.sh --help` lists its commands. Fix the real ones together, then build.
Each local build prints the same warnings first, but it does not stop for them.

The loops, from cheapest up:

1. `make compile` while fixing compile errors in package modules: `swift build` of the
   changed modules and their dependents, without Xcode. It goes on after a failure, so fix
   every error it lists before you run it again.
2. `make test-package T='Target[/Suite[/test()]],...'` for package test targets: `swift test`,
   no Xcode, no app. The first run compiles every package test target; later runs are
   incremental.
3. `make test [PLAN=<plan>] [T=...]` builds and runs one plan (table above) through
   xcodebuild. `T=` narrows any plan to the targets it names.
4. `make test-rerun PLAN=<plan> [T=...]` reruns the plan as last built, without the build
   system. Use it to rerun after reading a failure, not after an edit: it warns when a
   source changed since the build.

Rules that hold across all four:

- `T='Target/Suite'` runs a whole suite; `T='Target/Suite/method()'` one test. A comma
  list, `T='Target/SuiteA,Target/SuiteB'`, runs them all in one run. A selector that
  matches no test fails the run and names that selector.
- At the end, build only the Xcode products the change reaches, one target each:
  `make build-app`, `make build-cli`, and `make build-tests` (every bundle of a plan,
  `PLAN=UnitTests` by default, without running a test).
- `COVERAGE=1` checks that the branch's changed lines ran in a test, and with
  `PLAN=UnitTests` also the coverage floors, as CI does. Under the floor, the check
  lists the changed lines no test ran. Run `make test PLAN=UnitTests COVERAGE=1` locally
  only when a change deletes tests, because only the whole plan checks the floors.
- A failed run prints each failing test and its message from the result bundle.
  `python3 tools/xcresult_summary.py <bundle>` prints it again. Do not hand-parse
  `.xcresult` JSON.
- Every plan sets a time allowance. A test that fails on it is a hang to fix, not a
  limit to raise: a raised limit hides the next hang too.

## Long runs

These commands build, so the background-shell rule in the root `AGENTS.md` applies to them:
every `make test*` and `make build-*`, `make lint-index`, and `make install`. `git push`
builds nothing: the only git hook is `pre-commit`.

- Start the command itself in the background, not with `> file` redirection, and wait for
  the completion notification. Do not `cat` the task output, `sleep`, or loop on a log
  before it arrives; a hook blocks `sleep`. Each check is one more turn, and each turn
  re-reads the whole context. Wait for CI the same way, with `make ci-wait`.
- The output already lists each error once, with repository paths. Read it from the
  notification. Open the transcript only when the output says errors were not shown.
- `make tour-check` draws no frame while the screen is locked, so it times out. Check
  `ioreg -n Root -d1 | grep CGSSessionScreenIsLocked` before you suspect the code.
- After a failed compile the build drops the driver records of the failed targets itself
  (`docs/opensky/tools/build-system.md`). Do not delete `.swiftmodule` folders by hand.

## UI tests

`make test PLAN=UITests` is the slowest run here. Each UI test launches and drives the app for about
15 to 25 s, so the whole plan takes many minutes after the build. It also takes over the
screen while the user may be working.

- Run it only when the change can break what a UI test checks: a new or changed UI test, or
  a changed launcher control or accessibility id that a UI test uses. Then run only those
  tests with `T='Suite/test()'`.
- Do not run it as a routine check for engine, parser, rendering, tooling, or docs changes.
  The unit tests and the `make build-*` targets cover those. Write `UI tests not run: no UI test
  path changed` in the `Tests:` section.

## Real-data runs

These guard the machine and are not optional:

- Real-data tests go through `make test` with a real-data plan only. It runs
  under the memory watchdog; a raw `xcodebuild` against the install once ran to 30 GB and locked the
  machine.
- Iterate with `T=...` on one test, and rerun it only after a change that could alter the
  result.
- A perf gate carries the `.perf` tag; `make test PLAN=Perf` runs every one, built optimized.

## Flaky tests

A test that fails, then passes on the same code, is flaky. Do not rerun it until it passes,
and never add a retry: both hide a real bug. `make test T='Target/Suite/test()' N=100`
shows it fails sometimes. Then disable it with
`.disabled("flaky: #NNN")` and open a `bug` issue with the failure message and how often it failed.

## Report it

The commit body's `Tests:` section lists what ran and its result, and what was deliberately
not run and why (for example, `real-data tests not run: no real-data path changed`). It is a
record of the evidence, not a list to fill: one quick run that covers the change is a
complete entry. If something could not be verified, say so plainly rather than implying it
was.
