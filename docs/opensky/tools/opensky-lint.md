---
type: Tool
title: OpenSky linter
description: The fast linter for this project - what belongs in it, how to add a rule, and how its
  import rules prove a missing import without a build.
tags: [tool, lint, swift, imports]
---

# OpenSky linter

`make lint-fast` runs `tools/opensky-lint/`, a linter in Rust for the mistakes that SwiftFormat and
SwiftLint do not find. `make compile`, `make test-package`, and every `xcodebuild` run print its
warnings first. It checks the files the branch changed. It changes no file, and a warning fails
nothing. CI does not run it.

## What belongs in it

A rule belongs here when it can be decided from the source alone and at least one of these holds:

- No standard Swift tool checks it.
- It needs more than one file, such as which module declares a type.
- Agents often get it wrong, and the compiler or a slow check finds it late.

Speed comes first, because the linter runs before every build. A rule reads the shared index and
opens no file itself. Formatting stays with SwiftFormat, and a rule SwiftLint already has stays there.

A rule that must block a merge is a gate in `tools/lint/`, with a self-check.

## Adding a rule

1. Add a file to `tools/opensky-lint/src/rules/` with a `check` function. It gets the `Tree`: the
   changed files, the other files, and the index. It returns findings with a rule name.
2. Add it to `RULES` in `rules/mod.rs`.
3. Add a small tree with one planted mistake to `tests.rs`. The tests run each time the linter is
   built, which is once per change to its source.
4. Run it over the whole tree with `OPENSKY_CHECK_ALL=1 make lint-fast`. The tree on `main` is
   correct, so each finding there is a real leftover or a false one. `missing_import` skips such
   a run, because it needs unchanged files to compare with.

## Rules for its own code

`make check` formats the Rust code with rustfmt and checks it with clippy, the standard Rust linter.
`Cargo.toml` turns on the `all`, `pedantic`, and `nursery` groups and some stricter single rules.
Every finding is an error, `unsafe` code is forbidden, and a suppression such as `#[allow]` fails
`tools/lint/no-suppressions.sh`. The linter has no dependencies, so it builds in seconds.

## Missing imports

`MemberImportVisibility` makes every file import the module of each member it uses
([Modules](modules.md)). The compiler reports a missing import only when it reaches the file, and
often only one or two at a time, so each one can cost a build. The `missing_import` rule reports all
of them at once.

The linter indexes every declaration in `src/Sources` and `src/Tests`. Then it
follows the types through each changed file. In `body.phase == .lost`, it finds the type of `body`,
then the type of `phase`, and so the module that declares `lost`.

A use is proof when no imported module declares the member, and exactly one module the target can
reach does. The rule then looks for the same use in the files the branch did not change. Those files
compile, so when one of them has the use without the import, it proves nothing.

The warning names the use and the import to write, with `public` or `@testable` when the file needs
it. When no other file of the target imports the module, the warning also points to
`src/Package.swift`, which may lack the dependency.

## Public imports

The `public_import` rule warns when `public import` does not match the code. These
facts were found by compiling small samples:

- A public signature that names a type needs `public import` for its module.
- A stored property of a struct counts as public code at any access, even `private`. A conformance
  counts too.
- A function body, a computed property that is not public, and the default value of a property with
  a written type do not count. A `public import` that only they use is an error.

## What the import rules cannot see

- Members of system modules, such as `Foundation`.
- Types that need inference: the result of a generic function, a tuple that is taken apart, or a
  closure parameter outside of the common list functions.
- Initializers from a literal.

The compiler still reports these.

## Measuring a change to the import rules

A list with one `FILE MODULE` line per real compiler error shows what they catch. The
transcripts in `.logs/` hold those errors, as "missing import of defining module". On a tree that
compiles, run the linter with `--replay LIST` from the root of the checkout. It takes each import
away, reports whether the rule finds it, and counts the false findings over the whole tree.
