---
type: Tool
title: OpenSky linter
description: The fast linter for this project - its commands, what belongs in it, how to add a rule,
  and how its rules prove a mistake without a build.
tags: [tool, lint, swift, imports]
---

# OpenSky linter

`tools/opensky-lint.sh` is a command-line linter in Rust for the mistakes that SwiftFormat and
SwiftLint do not find. The script builds the source in `tools/opensky-lint/` when it changed, then
passes its arguments on. There is no `make` target for it. `make compile`, `make test-package`, and
every `xcodebuild` run print its warnings first. It checks the files the branch changed. It changes
no file, and a warning fails nothing. CI does not run it.

## Commands

`tools/opensky-lint.sh --help` prints the help. Each command has its own page, such as
`tools/opensky-lint.sh check --help`.

| Command | What it does |
| --- | --- |
| `check` | Warns about mistakes in the changed files. This is the default |
| `rules` | Lists the rules, or explains one: `rules member` |
| `replay` | Measures the import rules on a tree that compiles |
| `help` | Shows the help for a command |

`check` compares with `origin/main`. It can also take single files, `--base COMMIT`, or `--all`.
`--rule member` runs one rule, `--strict` makes a warning fail, and `--timings` shows which step is
slow.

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
2. Add it to `RULES` in `rules/mod.rs`, with a summary and an explanation for the `rules` command.
3. Add a small tree with one planted mistake to `tests.rs`. The tests run each time the linter is
   built, which is once per change to its source.
4. Run it over the whole tree with `tools/opensky-lint.sh check --all`. The tree on `main` is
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

Sometimes the type stays unknown. Then the name of the member alone can be proof, when no other
module could be meant and at least 3 unchanged files use it with the import.

A use is proof when no imported module declares the member, and exactly one module the target can
reach does. The rule then looks for the same use in the files the branch did not change. Those files
compile, so when one of them has the use without the import, it proves nothing.

The warning names the use and the import to write, with `public` or `@testable` when the file needs
it. When no other file of the target imports the module, the warning also points to
`src/Package.swift`, which may lack the dependency.

### System modules

The linter cannot read the source of `Foundation` or `simd`. It learns from the unchanged files
instead. For example, each file that uses `Data` imports `Foundation`, so a changed file that uses
`Data` needs it too. The rule needs at least 12 such files, because a few files can share an import
by accident. It also learns calls by their first label, such as `String(format:)`.

It says nothing for a file that imports a module such as `AppKit` or `Metal`. Those bring
`Foundation` along, so the source does not show whether the file still needs its own import.

## Public imports

The `public_import` rule warns when `public import` does not match the code. These
facts were found by compiling small samples:

- A public signature that names a type needs `public import` for its module.
- A stored property of a struct counts as public code at any access, even `private`. A conformance
  counts too.
- A function body, a computed property that is not public, and the default value of a property with
  a written type do not count. A `public import` that only they use is an error.

## Members, protocols, and public types

These rules use the same index and the same types as the import rules.

- `member` reports a member that its type does not have, such as `door.isOpn`. It also reports a
  private member of another file, an internal member or initializer of another module, and a change
  to a `private(set)` property.
- `conformance` reports a type that lacks something its protocol asks for. It compares names and
  parameter labels, not types. It also reports a type that cannot be `Equatable` or `Hashable`,
  because it holds a value that is not.
- `public_type` reports a public declaration that names a type of its module that is not public.

A wrong warning costs more trust than a missed mistake, so a rule says nothing when it does not know
everything about a type. For example, a class that inherits from `NSView` has members the linter
cannot see. `family.rs` lists the system protocols whose members it knows, such as `Hashable`. A name
that is also a generic parameter somewhere in the tree is skipped too.

A branch can break a file it did not touch, for example when it removes a member or makes a type
internal. The linter reads the names of removed declarations from the diff. Then it checks the
unchanged files that use such a name, and reports only mistakes about it.

These rules do not check the arguments of a call, the type of a value, or a name without a dot.

## What the import rules cannot see

- Rarely used members of system modules, and any in a file that imports a module such as `Metal`.
- Types that need inference: the result of a generic function, a tuple that is taken apart, or a
  closure parameter outside of the common list functions.

The compiler still reports these.

## Measuring a change to the import rules

The compiler knows the right answer for every file that is already in the tree. After
`make lint-index`, this lists each import that the compiler needs, one `FILE MODULE` line each:

```sh
python3 tools/lint-index/needed-imports.py <DataStore> "$PWD" > needed.txt
```

`<DataStore>` is `Index.noindex/DataStore` in the index build tree. Then run the linter with
`replay needed.txt`. It takes each import away in turn, and reports
which ones the rule finds and how many files get a false finding. For an import it misses, it also
prints what it saw and could not use.

The replay has a blind spot. The file it tests also counts as evidence, so a rule that learns from
too few files looks better than it is. Before you trust a number, also remove some imports in a
copy of the tree, and give the linter those files as the changed ones with `check --stdin`.

Measure another rule the same way. Plant mistakes in a copy of the tree, such as a member with a wrong
name, and count how many the rule finds. `check --all` on a tree that compiles shows its false ones.
