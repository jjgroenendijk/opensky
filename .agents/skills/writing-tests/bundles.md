# The Xcode test bundles

Rules for the three places a package test target cannot replace.

- OpenSkyTests
- HostedTestSupport
- OpenSkyRealDataTests

## OpenSkyTests

The suites that need the app module, an acceptance chain, or two feature implementations.
The last kind lives in `<Feature>/`, for example `Magic/CasterRuntimeTests`. Every other suite
goes in a package test target, including one that builds a `Renderer`.

`src/Tests/HostedTestSupport/` holds the fixtures this bundle shares with
`OpenSkyRealDataTests`; `Support/` holds the ones only this bundle uses. Other fixtures come
from the testing and fixture libraries through `OpenSkyTestSupport`.

Compile and run failures this target produces:

- A test that touches `Renderer`, `MTKView`, AppKit, or MetalKit is `@MainActor`. Missing it
  is the most common compile error here (`error: main actor`). Copy
  `GameViewControllerScreenshotTests`.
- A test that renders gates on `OffscreenRendererFixture.hasMetal4Device`, so a CI runner
  without a Metal 4 GPU skips it. A test that only builds a cell scene gates on
  `CellSceneBuilderFixture.hasDevice`.
- Here `GameDataLocator` withholds every data root, so a suite that reads the install belongs
  in `OpenSkyRealDataTests`.
- `print()` shows in the live console but not in the result bundle. To keep a result, assert
  on the value or write an artifact to `.logs/`.
- An accessibility ID is pinned twice: as a literal in a unit test (`LauncherTests`), and
  through `OpenSkyUITests`, which proves the view hierarchy reaches it.

## HostedTestSupport

Test support compiled into two bundles, `OpenSkyTests` and `OpenSkyRealDataTests`, which
cannot import each other. Membership follows the folder.

A fixture, fake, or harness belongs here when it has no `@Test` of its own, needs the app or
two feature implementations, and a suite in each bundle uses it: the fake world providers,
the acceptance harnesses, and chains such as `CombatCastingChain`. A file here compiles
twice, so keep the set small:

- needs neither the app nor two implementations: a testing or fixture library;
- used by one bundle only: that bundle's own `Support/` folder.

A `@Test` here would run in both bundles, so it would also run under the `RealData` plan.
Nothing checks this; it is a review point. A suite that shares a fixture keeps its tests in
its own type and the fixture in another, as `CellStreamerTests` and `CellStreamerFixture` do.

A type that only shares constants gets its own namespace, as `WorldTimeAcceptanceClock` does.
`make fix` rewrites a static-only `struct` to an `enum`, which a Swift Testing suite cannot be.

The default actor isolation is the main actor here too: a fake that touches AppKit is
`@MainActor`, and an extension of a `nonisolated` type says `nonisolated extension`.

## OpenSkyRealDataTests

Every env-gated suite that runs against the user's own Skyrim SE install, and nothing else.
The `RealData` plans select this target. Checking a hypothesis against the install is a
different job: the `probing-real-game-data` skill covers it.

Copy the shape of `CellRenderRealDataTests.swift`: gate every test on `RealDataEnvironment`
(`.enabled(if: RealDataEnvironment.hasDataRoot)`, or `canRender` when it also needs a Metal 4
device), then `try #require(RealDataEnvironment.dataRoot)`. Do not declare a `dataRoot` or
`device` of your own. Inside a test host, `GameDataLocator` withholds every other data root,
so a suite that forgets its gate cannot reach an install.

Shared loading goes in a fixture, not in each suite: `RealDataInstall` loads `Skyrim.esm`
with its texture and mesh libraries, `PlayerBodyFixture.stage()` stands the player in a cell,
and `HeimskrFace` frames an actor's head. Keep one gated suite per file, named after the file.
A gated suite outside this folder would never run (gate: `tools/lint/realdata-plan.sh`).
Support code only these suites use stays here.

No game-derived bytes leave a run: assert on counts, editor IDs, and shapes, and write any
artifact, a render capture included, to `.logs/` through a run directory. Find `.logs/` with
`RepositoryLogs.directory()`, never `#filePath`. Compare offscreen frames with
`RenderedPixels`. Run these suites only through `make test` with a real-data plan
(`testing-and-verifying` skill).
