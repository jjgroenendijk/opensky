---
name: writing-engine-code
description: Writes and moves Swift code under src/Sources in OpenSky - which folder a file
  goes in, extension file names, where game logic lives, splitting a long file or a type,
  Swift 6 isolation and public API rules, shared Swift-to-Metal structs, and bulk edits
  across many files. Use when adding, moving, splitting, or refactoring any Swift or Metal
  file under src/Sources, adding a module, or making the same edit in many files.
---

# Writing engine code

The module list, the layers, and the import rules are in `docs/tools/modules.md`.
`docs/tools/swift-toolchain.md` explains the isolation patterns. Most rules below name the
gate that checks them; the rest are what no gate can see.

## Folder layout

- No Swift file sits loose at the root of `OpenSky/`, a multi-format `OpenSkyFormats*/`, or
  `OpenSkyWorld/`; each goes in a folder. `OpenSkyGameData/` and the feature modules
  are small enough to stay flat. `OpenSkyRendering/` keeps the renderer at its root and puts
  `Terrain/`, `Weather/`, `Effects/`, `TextureStreaming/`, and `RayTracing/` in
  folders. `OpenSkyRenderCore/` and `OpenSkyRenderResources/` put every file in a folder.
- `OpenSky/` (app only): `Shell/` (app lifecycle, windows, settings, theme), `Launcher/`
  (the start window and its pages), `GameView/` (`GameViewController`, the world adapters,
  and the menu controllers), and `Resources/`.
- `OpenSkyFormats*/`: one folder per format (`BSA/`, `NIF/`, `DDS/`, ...), plus `Binary/`,
  `Compression/`, and `Geometry/`. A module named after its one format (`OpenSkyFormatsESM`,
  `OpenSkyFormatsPEX`, `OpenSkyFormatsSWF`) keeps the format at its root, because a folder
  with the module's own name says nothing (`OpenSkyFormatsESM/Records/`). Its test target
  and its `OpenSkyFormatsTesting` folder follow the same layout.
- `OpenSkyWorld/`: `Benchmark/`, `Session/`, and `Streaming/`. Every other world domain is its
  own flat module, such as `OpenSkyPlayer/` or `OpenSkyCells/`
  (`docs/tools/modules.md#world-domains`).
- A package module never imports a module above it; behaviour that needs a higher layer goes
  in an extension file up there (gate: `tools/lint/module-graph.sh`).
- An extension file is named `Type+Feature.swift`, for example
  `Package+Schedule.swift`. File names stay unique inside a target, because Swift rejects
  two files with one name in the same module.
- Game logic goes in a coordinator in its feature module, never a `GameViewController+X.swift`
  file, which the package tests and the CLI cannot reach (gate: `syntax-rules.sh`
  `game_view_controller_extension`). `VendorCore` with `VendorCoordinator` is the example.

## Splitting a file or a type

- At the file-length warning, split into a satellite file (`Renderer.swift` ->
  `RendererScenePass.swift`); check first which members need same-file `private(set)` access.
  Past the parameter or tuple cap, introduce a struct (gate: SwiftLint).
- To split a type for its fan-out, move the members into a top-level `final class` or
  `struct` in the same file, not one nested in an extension. Keep the moved bodies at their
  old indentation, and store what they read as properties of the same name. CI's diff
  coverage ignores a moved block only when its text is unchanged; nesting adds indentation,
  so every line counts as new and an untested path fails the coverage floor.
- A part that holds its owner (`let owner: Owner`), and that the owner creates, forms a
  rule 4 cycle. Declare the part's struct in the owner's file and put its body in an
  extension in its own file: the cycle gate counts a type in the file that declares it.

## Swift conventions

- Swift-to-Metal shared structs go in `OpenSkyShaderTypes/ShaderTypes.h` with explicit
  `simd`-aligned layout. There is no bridging header, so a Swift file that uses one writes
  `import OpenSkyShaderTypes`. Metal shaders keep writing `#import "ShaderTypes.h"`.
- Every target is in Swift 6 mode (gate: `tools/lint/swift-baseline.sh`).
- The default actor isolation is `MainActor`. An extension of a `nonisolated` type is
  declared `nonisolated extension` unless it deliberately names a global actor, because the
  type's isolation does not carry into a separate extension. Isolation is per declaration,
  not per file: a `private` helper below a `nonisolated` type is main-actor isolated until
  it says otherwise.
- A declaration in a package module that other modules use is `public`. A struct another
  module builds needs an explicit `public init(...)`, because the implicit memberwise one
  stays internal. A public value type states `Sendable` itself, because Swift does not infer
  it across a module boundary.
- Every file that uses a module writes its own `import`. New modules and their dependencies
  go in `src/Package.swift`, never in the project file.
- `any X`, `internal` imports, and `unsafe` marks: the compiler enforces them (gate:
  `tools/lint/language-rules.sh`, `docs/decisions/language-rules.md`). Metal needs
  `@preconcurrency @unsafe import`.
- No `try?` except on `removeItem` and `close`: a failure the game survives goes through
  `attempt { try call() }`, any other throws a typed error (gate: `tools/lint/error-handling.sh`).
- Game rules read no system random source or clock, and no module adds a mutable static or a
  singleton: pass a seeded generator and the time in (gate: `tools/lint/deterministic-rules.sh`).
- `make fix` (SwiftFormat) can produce code that no longer compiles: it rewrites
  `x.count == 0` as `x.isEmpty` on a type with no `isEmpty`, and it moves `@MainActor` onto
  a `nonisolated extension`. `make check` does not compile, so build after `make fix`. Give a
  collection type that has `count` an `isEmpty` too.

## Bulk edits

- Make an edit that repeats across many files with a script, then review `git diff --stat`
  and a sample of the hunks. Do not read and edit each site in the conversation. Each file
  read stays in context for the rest of the session, so per-site edits cost far more.
- For a whole-tree change, such as a new compiler feature or lint rule, list every
  violation in one pass: a static scan, or one build with warnings that are not errors, so
  every module reports. Fix them with a script and build once. A loop of "build, fix the next
  layer, build again" sees one module layer per two-minute build.
- After adding or widening a lint rule, run `OPENSKY_CHECK_ALL=1 make check`. A plain
  `make check` lints only the Swift files the branch changed, but CI lints every file.
- Comments: `make dump-comments ARGS='src/Sources/X' > .logs/comments.txt` prints only the long
  blocks, each under a `=== path:first-last` header. Rewrite the text under each header,
  leave a body empty to delete the block, then run `make apply-comments ARGS=.logs/comments.txt`.
