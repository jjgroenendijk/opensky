---
type: Decision
title: The Modular Architecture
description: Why OpenSky lays its modules out by The Modular Architecture (TMA) without Tuist,
  the rules the module-graph check enforces, the layer list, and the allowed exceptions.
tags: [decision, architecture, modules, swiftpm, lint]
---

# The Modular Architecture

OpenSky follows [The Modular Architecture](https://tuist.dev/en/docs/guides/features/projects/tma-architecture)
(TMA). A feature is a set of targets: `Feature`, `FeatureInterface`, and `FeatureTests`, plus
an optional `FeatureFixtures` (see below). A feature uses another feature only through its
Interface. The app and `OpenSkyCLI` build the implementations and
pass them in (dependency injection).
[Swift modules](../tools/modules.md) describes the layout and the `src/Package.swift` helpers.

## Why TMA

- A feature builds and tests alone. A change to magic does not rebuild combat, because combat
  imports only `OpenSkyMagicInterface`.
- The Interface is the public API. What another feature may call is one small module, not
  every `public` declaration in the implementation.
- A test uses a fake from a `Testing` library instead of the real runtime.

## Why one Testing library for all features

TMA gives each feature its own `FeatureTesting` target. OpenSky keeps the fakes of every feature
Interface in one library, `OpenSkyFeaturesTesting`, as it keeps one testing library per layer
([tests](../tools/modules.md#tests)). Every target costs manifest and graph time on each build, and
a fake depends only on Interfaces, so one shared library builds no feature implementation.

## Why no Tuist

TMA is a set of rules, not a tool. Tuist generates Xcode projects, and OpenSky already avoids
project-file edits: target membership follows the folder, and `src/Package.swift` declares every
module ([build system](../tools/build-system.md)). A second project generator would add a tool
and a second source of truth. So the rules are checked on the package graph instead.

## Why no Example apps

TMA gives each feature an `Example` app that runs the feature alone. In OpenSky the feature's
`openskycli` command, and `openskycli game` in the running app, do that job. So there
are no `Example` targets.

## The check

`tools/lint/module-graph.sh` runs `tools/lint/module-graph.sh`. It reads the graph from
`swift package dump-package` and the `import` lines of each target, so it needs no build and
runs in about a second. `make lint` runs it, so `make check`, `make fix`, and CI run it too.

| Rule | What it says | Status |
| --- | --- | --- |
| 1. Layers | A lower module depends only on a module in a lower layer. It never depends on an Interface, a feature, or a composition module | Gate |
| 2. Feature -> Interface | A feature depends on lower modules and on Interfaces only, its own included | Gate |
| 3. Thin Interface | An Interface depends on lower modules and other Interfaces only | Gate |
| 4. Testing -> Interface | A `Testing` library depends on no feature implementation and no `Fixtures` library. A `Fixtures` library depends on no implementation but its own feature's | Gate |
| 5. Tests -> own feature | `FeatureTests` depends on no feature implementation and no `Fixtures` library but its own. An adapter module's tests may also use the feature the adapter serves, because the adapter's API names its types. A test that needs two real implementations goes in `OpenSkyTests` | Gate |
| 6. Complete sets | Every feature has its `Interface` and `Tests` targets, or an exception with a reason. Every Interface has its feature | Gate |
| 7. Declared imports | Every `import` of a package module names the target itself or a declared dependency | Gate |
| 8. Composition | `OpenSkyPreview`, the app, and the CLI may depend on anything | Allowed |
| 9. World domains | A domain of the world feature depends on lower modules, Interfaces, and earlier domains. Of the features, only `OpenSkyWorld` depends on a domain. Every domain has a `Tests` target | Gate |
| 10. Renderer | `OpenSkyRendering` depends only on the formats, `OpenSkyGameData`, the asset cache, `OpenSkyRenderCore`, `OpenSkyRenderResources`, and its draw helpers. Game state reaches it in `RenderFrameInput` | Gate |
| 11. Interface exports | An Interface publicly imports only lower modules and other Interfaces, and no file uses `@_exported import` | Gate |
| 12. Used dependencies | Every declared dependency of a target is imported by at least one of its files | Gate |
| 13. Stable dependencies | A module under `src/Sources/` depends only on a module whose instability is not higher than its own, or on an Interface | Gate |
| 14. Adapter modules | An adapter module depends on lower modules, Interfaces, `OpenSkyWorld` and its domains, and the implementations of its own feature group, never on another feature's implementation | Gate |

Rule 14 keeps the rule that features meet only through Interfaces true inside the adapter
modules too. `ADAPTER_OWNER` in `module-graph.sh` names each module's feature group: one
feature, such as `OpenSkyProgression` for `OpenSkyProgressionAdapters`, or several that have no
adapter module of their own, such as `OpenSkyCrime`, `OpenSkyDialogue`, and `OpenSkyQuests` for
`OpenSkyStoryAdapters`. The world feature and its domains
are allowed, because they are the running session every adapter connects to: the session's
loaded data, `WorldDataStores`, lives in `OpenSkyCells`, and the session stage holds
`GameSession`, whose members are domain types such as `WalkController`.

Rule 7 matters because Xcode builds all package modules into one product. A module can then
compile with an `import` it never declared, and break later in `swift test` or on another
build order.

Rule 12 keeps the declared graph equal to the used graph. The stability check reads the
declared edges, so an edge no file uses would make a module look less stable than it is. A
test target lists `OpenSkyTagsTesting` itself when it tags its tests.

Rule 13 is the stable dependencies principle. Instability is `I = out / (in + out)`: `out` is
the number of modules a module depends on, and `in` is the number of targets that depend on
it. Example: `OpenSkyRendering` depends on 9 modules, and 36 targets depend on it, so its
instability is 9 / 45 = 0.2. A module with `I` near 0 is depended on by many and changes
rarely; a module with `I` near 1 depends on many and changes often. The count takes in every
target, test targets included, because a test that imports a module also breaks when it
changes. Three kinds of edge are left out:

- An edge to an Interface. An Interface holds only ports and shared values, so a new user
  makes it more abstract, not less stable.
- An edge from `OpenSkyPlay`, the game session of both apps. It imports nearly every module, as
  an app does, and the apps are not in the package graph.
- An edge from a `Testing` or `Fixtures` library. Only tests use them, and they build what a
  test needs, whatever its layer.

There is no margin: a module at 0.481 may not depend on one at 0.486. When an edge fails, move
the shared type down into the more stable module, pass the value in through a port, or make
the type generic over the part that names the less stable module. `PlayerRigAssembly` is
generic over its asset for this reason: the interface module holds the rig, and only the
player module names the renderer's `ActorRenderAsset`.

`src/Package.swift` checks rules 1 and 2 partly too, when the manifest loads. It rejects a
dependency on a module declared later, and a dependency on a feature implementation. The
script adds the layer list, the Interface rules, the complete sets, and the imports.

## Fixtures libraries

Some fixtures need the feature's own implementation. Two examples: `FakeCombatWorld` fakes
`CombatLoopWorld`, a seam that `OpenSkyCombat` declares, and `CellStreamerFixture` builds a
real cell streamer. The feature's tests and the acceptance chains in the Xcode bundles both use
them, and a test target cannot import another test target. TMA has no target for this, so
OpenSky adds one: `FeatureFixtures`, such as `src/Tests/OpenSkyCombatFixtures/`.

Rules 4 and 5 keep it narrow. A `Fixtures` library may build only its own feature, and only
`FeatureTests` and the Xcode bundles link it. So another feature's tests still reach the
feature only through its Interface and its `Testing` fakes.

A fixture that needs two implementations is integration support. It goes in
`src/Tests/HostedTestSupport/` when both Xcode bundles use it, else in `src/Tests/OpenSkyTests/Support/`.

## The layers

The lower modules sit in layers, and the one list of them is `LAYERS` at the top of
`tools/lint/module_layers.py`, lowest layer first. A new lower module goes into that list.

A target outside it is an Interface, a world domain, a feature, or a composition module. The
module-graph check tells them apart by name: an Interface ends in `Interface`, a domain is listed in
`DOMAINS` in the same file, and a composition module ends in `Adapters` or is listed in
`COMPOSITION` in `tools/lint/module-graph.sh` ([world domains](../tools/modules.md#world-domains)).
Anything else is a feature, so a new module must bring its full set or an exception.

## Exceptions

A feature that lacks a target of its set needs an entry in `MISSING` in
`tools/lint/module-graph.sh`, with the reason. The list is empty: every feature has its full set.
An exception whose target now exists fails the check, so the list never goes stale.
