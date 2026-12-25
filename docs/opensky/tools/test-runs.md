---
type: Tool
title: Test runs
description: How test runs are put together - one plain xcodebuild call per test plan, the
  deadlock that keeps UI tests apart, tag plans, the RealData plan, code coverage, sanitizers, and
  where test time goes.
tags: [testing, tooling, xcodebuild]
---

# Test runs

This page explains how the commands on the [testing setup](../testing.md) page run. The xcodebuild
behaviors they depend on, with the dates they were seen, are on the
[environment](environment.md) page.

## Test plans

Which bundles a run touches is a checked-in test plan, not a flag. `make test PLAN=<plan>` is one
`xcodebuild` call on one plan, so the plan decides what runs. `tools/test.sh` adds only what a plan
needs around the call: the memory watchdog, the sanitizer shader copies, and the coverage checks.
A plan builds only the bundles it lists. The `OpenSky` scheme has these nine plans, under
`src/config/TestPlans/`:

| Plan | Test targets | Used by |
| --- | --- | --- |
| `UnitTests.xctestplan` | `OpenSkyTests` and every package test target | `make test PLAN=UnitTests`; CI on every push. The scheme default |
| `Quick.xctestplan` | every package test target, skipping the tests tagged `slow` and `gpu` through `OPENSKY_SKIPPED_TAGS` | `make test`, the default plan |
| `AgentControl.xctestplan` | `OpenSkyAgentControlTests` | `make build-app`, `make build-cli` in Debug, so the app and the CLI build in the test build context |
| `GPU.xctestplan` | the unit plan's targets, only the tests tagged `gpu` | `make test PLAN=GPU` |
| `UITests.xctestplan` | `OpenSkyUITests` | `make test PLAN=UITests` |
| `RealData.xctestplan` | `OpenSkyRealDataTests`, only the suites tagged `smoke`, plus the data root | `make test PLAN=RealData` |
| `RealDataAll.xctestplan` | `OpenSkyRealDataTests`, plus the data root | `make test PLAN=RealDataAll` |
| `Perf.xctestplan` | `OpenSkyRealDataTests`, only the tests tagged `perf`, plus the data root | `make test PLAN=Perf` |
| `Sanitizers.xctestplan` | the unit plan's targets, one configuration per sanitizer | `make test PLAN=Sanitizers SAN=thread`, `SAN=address`; the weekly CI workflow |

Each plan differs from the others in something a tag or a `T=` selector cannot change. A selector
only filters tests inside the bundles a plan builds, and a tag only selects tests:

- `UnitTests` and `Quick` differ in the bundles run: `Quick` leaves out `OpenSkyTests`. The scheme
  still builds the app and `openskycli` for each plan.
- `GPU` and `Perf` select one tag, and xcodebuild has no flag that selects a tag.
- `RealData`, `RealDataAll`, and `Perf` build the real-data bundle, whose host reads the install.
- `UITests` must not share a session with an app-hosted bundle (below).
- `Sanitizers` holds the two sanitizer build configurations.
- `AgentControl` is the smallest plan, the build context of a Debug app or CLI build.

Four layer plans, one per module layer, were removed: `T=` narrows `Quick` or `UnitTests` to the
same targets in one run. The Debug `build-app` and `build-cli` targets use
`build-for-testing` on the `AgentControl` plan rather than a plain `build`, because a plain build
compiles the package modules without coverage mapping and a test build with it, and the two
contexts rewrite the same intermediates (Code coverage, below).

`tools/lint/test-plans.sh`, part of `make lint`, checks the rules below that a machine can check:
every plan is in the scheme, sets the timeouts, sets no repetition, and selects no test by name. It
also checks that the Perf plan selects only the `perf` tag with the RealData data root, that the
`RealData` plan selects only the `smoke` tag and `RealDataAll` the whole target, that `Quick` sets
`OPENSKY_SKIPPED_TAGS` to `slow,gpu`, that no plan sets `skippedTags`, and that the sanitizer and
`GPU` plans list the unit plan's targets and set its environment.

## Timeouts

Every plan sets `testTimeoutsEnabled`, `defaultTestExecutionTimeAllowance`, and
`maximumTestExecutionTimeAllowance`. A test that runs past its allowance fails with its name and
"Test exceeded execution time allowance", and the test host is stopped. Without it, a hung test
blocks `xcodebuild` until someone kills it, as the `AVAudioPlayerNode.playerTime` hang did
([environment](environment.md)). This works for Swift Testing tests, both a test blocked on a
thread and one awaiting forever. Other tests in the same host stop with it and are not named.

An allowance has a minimum of 60 seconds. Each value sits well above the slowest test of the plan,
measured serially with `-parallel-testing-enabled NO`:

| Plan | Slowest test | Default | Maximum |
| --- | --- | --- | --- |
| `UnitTests` | 10 s | 120 s | 300 s |
| `UITests` | not measured | 300 s | 600 s |
| `RealData`, `Perf` | 152 s | 600 s | 1800 s |
| `Sanitizers` | 25 s | 600 s | 1800 s |
| `GPU` | 3 s alone, 118 s in a full run on a busy Mac | 1200 s | 1800 s |

A parallel run reports a test's time including its wait for the main actor, up to 20 s for a unit
test that alone takes milliseconds, so the unit allowance leaves room for that. A test that fails on
its allowance is a hang to find, not a limit to raise.

The tests of the `GPU` plan share one GPU, so on a busy Mac a correct test waits for the others
longer than it works. The trait `.unlessPlanSkips(.gpu)` therefore lets only twice as many `.gpu`
tests run at once as the Mac has cores. The others wait for a turn. A test has its own limit of 10
minutes, which starts with its turn. A test that hangs longer stops the test host, and the message is
`this test ran past its own time limit:` with the file and the name of the test. The allowance of
the plan also counts the wait, so it is larger.

## Tags

Swift Testing tags label suites and tests: `.gpu`, `.slow`, `.acceptance`, `.perf`, `.parser`, and
`.smoke`, from `src/Tests/OpenSkyTagsTesting/Tags.swift`. The `writing-tests` skill says which suite
carries which, and `tools/lint/test-tags.sh` checks the ones a machine can find.

A plan's `selectedTests` matches no Swift Testing test, but its `selectedTags` does. Each test
target entry takes `"selectedTags" : { "tags" : [ "perf" ] }`. The Perf plan runs only the tagged
tests of `OpenSkyRealDataTests` this way. xcodebuild has no flag that selects a tag, so a tag
run needs its own plan: `GPU` is the unit plan with every target narrowed to one tag, and `Quick`
is the package targets with two tags skipped.

A plan's `skippedTags` skips nothing on Xcode 27 ([environment](environment.md)). So `Quick`
sets the environment variable `OPENSKY_SKIPPED_TAGS=slow,gpu` instead, and every `.gpu` or `.slow`
test outside the real-data bundle carries the trait `.unlessPlanSkips(.gpu)`. The trait
turns the test off when the variable names its tag, and the run reports it as skipped. Other plans
do not set the variable, so the trait changes nothing there. `tools/lint/test-tags.sh` fails a tag
without its trait.

A tag cannot replace a plan. A plan chooses the bundles that are built and the environment of the
host; a tag only chooses tests inside them. So the real-data suites stay in their own bundle.

## Repeat runs and reruns

`make test T='Suite/test()' N=100` passes `-run-tests-until-failure -test-iterations N` and
stops at the first failure. It is a make target and not a plan configuration on purpose. A plan with
`testRepetitionMode` would repeat every run that uses the plan, and a retry on failure hides the
failure a flaky hunt is looking for. `tools/lint/test-plans.sh` fails a plan that sets either.

`make test-rerun PLAN=<plan>` runs `xcodebuild test-without-building` on the `.xctestrun` file
that the last `build-for-testing` of that plan wrote under `Build/Products/`. The `test` action
writes no such file, so `make test` runs `build-for-testing test-without-building` instead.
It skips the build system, so one suite reruns in seconds instead of the start-up cost below. It
tests the products as they were built: the target warns when a source under `src/Sources/` or `src/Tests/`
is newer than the file, and the warning means the result is for the old code.

`make test-package T='Target/Suite'` runs `swift test --filter` for package test targets. `T`
takes a comma list, and all entries run in one `swift test` call. `swift test` also exits 0 for a
filter that matches nothing, so the target first lists the tests with `swift test list` and fails
on an entry that matches none, before any test runs. It needs no Xcode and no app. SwiftPM links
every package test target into one bundle, so the first run compiles them all; later runs
recompile only what changed. It shares the `swift build` products of
`make compile`.

## Attachments

A green unit run writes a result bundle with no attachments at all, so the plans leave
`userAttachmentLifetime` and `systemAttachmentLifetime` at their defaults: deleting attachments on
success would save nothing. The unit plans set `diagnosticCollectionPolicy` to `Never`. With the
default, xcodebuild collected a system log archive after the last bundle finished, 60 MB of a
106 MB bundle and about 9 s of a 37 s test phase on 2026-10-05, on a green run too. The test
output, the failures, and the per-test durations stay in the bundle.

A failed run prints each failing test with its failure message, read from the bundle by
`tools/xcresult_summary.py`, so the cause shows without a second command.

When the test build fails, `xcodebuild` prints `** TEST BUILD FAILED **` and then still runs the
test bundles of the last good build. Those bundles were built against the old code, so they can
crash in many tests, for example after a struct gained a field. The result bundle holds those runs
and not the compile errors. So `tools/xcodebuild.sh` looks for that line in the transcript first.
When it is there, the run prints the compile errors from the transcript, shows no test results,
and fails.

`xcodebuild` builds every buildable in a scheme's Test action before it looks at `-only-testing`, so
a selector never saves building a bundle. A plan does, because the plan decides what is built.
`T=...` adds `-only-testing` on top of the target's plan. `T` takes a comma list, for example
`T='OpenSkyTests/SuiteA,OpenSkyTests/SuiteB'`, and each entry becomes its own `-only-testing` flag
in one `xcodebuild` call. `xcodebuild` exits 0 when a selector matches no test, so after the run
`tools/test-selectors.sh` reads the result bundle and fails the run for each entry that matched
nothing, with `selector matched no test: <entry>`.

No plan lists the UI bundle beside an app-hosted bundle, and this is on purpose. `OpenSkyTests` and
`OpenSkyRealDataTests` are hosted by `OpenSky.app`. Put either in the same session as the UI runner,
and xcodebuild starts the app as a test host with `libXCTestBundleInject.dylib`. The app then waits
in `-[XCTestDriver _prepareTestConfigurationAndIDESession]` for an IDE session that belongs to the
runner, while the runner waits for the app to enter automation mode. Neither moves, and after 60
seconds XCTest reports `Timed out while enabling automation mode`. The message names a permission,
which sent several searches looking for a missing grant, but it is a deadlock.
`-only-testing:OpenSkyUITests` does not avoid it, because a selector filters tests, not the targets
the session starts. Only the plan does.

## Start-up cost

A warm `xcodebuild test` spends about as long before the first test as on the tests. Measured on
2026-10-05 with the cache on the internal disk and nothing edited:

| Run | start | resolve | plan | build | test | total |
| --- | --- | --- | --- | --- | --- | --- |
| `PLAN=UnitTests`, after a `Quick` run | 2 s | 1 s | 6 s | 2 s | 31 s | 43 s |
| `PLAN=Quick`, after a `UnitTests` run | 1 s | 1 s | 6 s | 2 s | 26 s | 38 s |

`start` is xcodebuild scanning the package folder and loading the scheme and the manifest
before it resolves the graph; it grows with every visible file under the repository root, and
was 9 to 30 s while a link to the compilation cache store sat there
([the start-up scan](build-system.md#the-workspace-and-the-start-up-scan)). A change of
plan builds nothing, because the scheme builds the app-hosted bundle in every plan
([environment](environment.md#a-compilation-cache-hit-leaves-the-driver-record-dirty)).
Over three weeks of runs before the cache moved, the median whole-plan run took 7.5 minutes: the
difference was waiting on the external disk and on other sessions' builds. Each run pays the
start-up, so batch edits into one run, and rerun a built plan with `make test-rerun`.

### The test phase

When this was measured, the `Quick` plan ran 30 bundles on 6 test runners at once, in plan order,
133 s of runner time
in a 26 s span; the session logs in the result bundle (`xcresulttool export diagnostics`) hold
the timestamps. Launching a runner and loading its bundle costs 1 to 3 s per bundle, 68 s of the
133 s, so merging small bundles into fewer hosts is the next lever. Eight runners changed
nothing, and the longest bundles first saved 2 to 3 s: the span is set by the longest chains,
`OpenSkyPhysicsTests` at 17 s and `OpenSkyWorldTests` at 9 s. `UnitTests` adds `OpenSkyTests`,
26 s in the app.

`make test PLAN=RealData` and `make test PLAN=Sanitizers` start `tools/memguard.sh` beside the
call and turn parallel testing off, so one test host runs and the watchdog's cap is per run. `CAP=MB`
changes the cap.

`make test PLAN=RealData` runs the `RealData` plan, which selects the `smoke` tag: one quick suite per
format family and subsystem, so a change gets a real-data check in minutes. `PLAN=RealDataAll`
runs the whole bundle, for a milestone acceptance.

## The RealData plan

`src/config/TestPlans/RealData.xctestplan` holds a literal install path. A plan value is not
macro-expanded, so `$(OPENSKY_DATA_ROOT)` would arrive as those characters. The `RealDataAll` and
Perf plans hold the same path, and `tools/lint/test-plans.sh` fails when they differ. An exported
`OPENSKY_DATA_ROOT` wins over it for one run: `make test` passes it on as
`TEST_RUNNER_OPENSKY_DATA_ROOT`, and only when it is set. An empty override would hide the plan's
path.

A plan's `selectedTests` does not match Swift Testing tests: selecting any runs zero tests. So the
plans select the whole target, or a tag, which do work. That is why the real-data suites are their
own bundle. The shared fixtures compile into both bundles.

`tools/lint/realdata-plan.sh`, part of `make lint`, checks that every suite with a `@Test` that reads
`RealDataEnvironment` or declares a `dataRoot: GameDataRoot?` is in `src/Tests/OpenSkyRealDataTests/`,
that the plan selects that target and nothing narrows it, and that no plan lists an app-hosted
bundle beside `OpenSkyUITests`.

## Code coverage

The unit, UI, and sanitizer plans gather line coverage for the `OpenSky` target and the package
modules only, so the number is about engine code, not the test bundles. `make test COVERAGE=1`
passes `-enableCodeCoverage YES` and runs the coverage checks. A run without it passes `NO`,
because gathering and merging the profile adds time to every run. CI runs
`make test PLAN=UnitTests COVERAGE=1` on every push.

The plan's target list scopes only the report. A test build compiles every target with
`-profile-coverage-mapping -profile-generate`, test bundles and fixtures included. A plain `build`
compiles without them, and both write the same package intermediates under `Build/`.
Without a fix, `make build-cli` after `make test` would recompile the whole engine, and the
next test build would do it again. `tools/xcodebuild.sh` therefore passes
`CLANG_COVERAGE_MAPPING=YES` on every Debug command line. It has to be
the command line: xcodebuild sets this setting per action above `src/config/Build/Overrides.xcconfig`,
so an xcconfig value does not reach the compiler. A Release build stays without coverage. An
instrumented program writes `default.profraw` into its working directory when it exits;
`.gitignore` covers it.

The checks in `tools/coverage/` read `Build/ProfileData/*/Coverage.profdata` with `llvm-cov`, not
the result bundle with `xccov`. Each package module builds into its own framework under
`PackageFrameworks/`, and the bundle lists none of them as a coverage product. So `xccov` reports
only the app, with no files: `xccov view --report --only-targets` on a `UnitTests` bundle printed
one row, `OpenSky.app 0 0.00%`, on 2026-11-09 with Xcode 27.2. Each test run rewrites that profile,
so `make test COVERAGE=1` also keeps a copy as `Build/ProfileData/<PLAN>.profdata`. The checks merge
the newest profile with every kept copy that is newer than the last change under `src/Sources/` or
to `src/Package.swift`, with `llvm-profdata merge`. So a `PLAN=Quick` run and then a
`T=OpenSkyTests` run count the app-hosted suites as CI's whole plan does, and a copy from before a
source edit drops out. A filtered run covers less and reads too low.

`make test PLAN=UnitTests COVERAGE=1` fails when a parser module, a game-rule module, or a pure core
file is under its floor in `tools/coverage/floor.sh`. Only the whole plan runs every module's tests,
so only it checks the floors. Every `COVERAGE=1` run fails when the lines a branch changes in
package modules, or a function it adds, did not run in a test, and lists the lines no test ran. CI
diffs a pull request against its base and a push to `main` against itself. The values and their
reasons are in [Test order and coverage rules](../decisions/test-coverage-rules.md).

## Sanitizers

`make test PLAN=Sanitizers SAN=thread` and `SAN=address` run the unit bundles under runtime
sanitizers. Three things make this worth the
time: ffmpeg is reached across a C boundary where Swift's safety stops, the parsers slice
`UnsafeRawBufferPointer` over memory-mapped archives, where a bad read lands in mapped memory instead
of failing a bounds check, and much of the engine's concurrency is in `nonisolated` code that Swift
6 does not check statically.

| Configuration | Plan options | Products |
| --- | --- | --- |
| `Thread` | `threadSanitizerEnabled` | `Build/Products/Variant-TSan/` |
| `Address` | `addressSanitizer.enabled`, `undefinedBehaviorSanitizerEnabled` | `.../Variant-ASan-UBSan/` |

The two sanitizers cannot share a build. xcodebuild builds every configuration in a plan even when
told to run one, so each target narrows what runs, not what compiles. That is why this is its own
plan: as configurations on `UnitTests`, the sanitized builds would compile on every `make test`. The
first run of each configuration recompiles everything, so the weekly CI workflow runs both, not a
local session. A sanitizer report shows as a failing test. Both configurations were clean when
added, so a new report is a regression, and a real one becomes its own GitHub issue.

## Where test time goes

Building costs more than testing. Cross-module incremental builds are on, so a test bundle
recompiles only files that use a changed declaration. Inside one module, most test files use most
of it, so a change to a widely used engine type still recompiles most of `OpenSkyTests`. The parser
tests are in their own bundle over their own module, so an engine change does not recompile them
([Swift modules](modules.md)). An edit inside one function body recompiles one file. The
shared compilation cache removes the cold first build in a new worktree ([build system](build-system.md#one-store-for-every-worktree)).

Swift Testing reports a duration that includes time a `@MainActor` test waited for the main actor.
So durations from a parallel run are not a cost profile. Measure one test with
`-parallel-testing-enabled NO`.
