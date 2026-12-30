---
name: implementing-format-parsers
description: Reverse-engineers and implements a Skyrim SE file format - spec citation rules,
  probe discipline, the module a parser goes in, pure parsing with typed errors, synthetic
  fixtures, and the docs/formats page. Use when adding or changing any parser for ESM
  records, BSA, NIF, DDS, HKX, PEX, SWF, audio, or LOD data.
---

# Implementing a file format

## 1. Find the source

- Start with the format's page in `docs/skyrim/formats/`. A field marked `[likely]` is not
  confirmed yet: check it on the install before you build on it.
- Otherwise use the source code of a modding tool: xEdit (SSEEdit) `wbDefinitionsTES5.pas`, NifTools
  `nif.xml`, or BSArch. Note the exact version or commit you read, because the page cites it, and
  confirm each field on the install. Do not use a wiki (`using-outside-sources`
  skill).
- No tool covers it -> do not guess. A guessed byte layout is wrong more often than not.
  Write a probe (`probing-real-game-data` skill), and flag the uncertainty in the page.
- Before you read or cite a source not listed here, load the `using-outside-sources` skill.
  It says which sources are allowed and what may be taken from them.
- Upstream hosts have access quirks (blocked hosts, non-default branches). Check
  `docs/opensky/tools/environment.md` before fighting a 403 or a 404.

## 2. Pick the module and a model

Each format family is one module, and it imports only `OpenSkyFormatsCore`
(`docs/opensky/tools/modules.md` lists the families; `tools/lint/module-graph.sh` fails on another import).
The parser goes in `src/Sources/OpenSkyFormats<Family>/<Format>/`.

Copy the shape of an existing format:

| Kind | Parser | Fixture | Unit tests | Page |
| --- | --- | --- | --- | --- |
| Binary container | `src/Sources/OpenSkyFormatsCore/BSA/BSAArchive.swift` | `src/Tests/OpenSkyFormatsTesting/Core/BSA/BSAFixture.swift` | `src/Tests/OpenSkyFormatsCoreTests/BSA/BSAArchiveTests.swift` | `docs/skyrim/formats/bsa.md` |
| ESM record | `src/Sources/OpenSkyFormatsESM/Records/Footstep.swift` | `ESMFixture` in `src/Tests/OpenSkyFormatsTesting/ESM/` | `src/Tests/OpenSkyFormatsESMTests/Records/FootstepRecordTests.swift` | `docs/skyrim/formats/footstep.md` |

The real-data check of the record model is
`src/Tests/OpenSkyRealDataTests/Formats/ESM/Records/FootstepRealDataTests.swift`.

## 3. Write a pure parser

Parsers are pure: bytes or a record in, values out. The model files show each rule.

- The parse entry point takes `Data` or an `ESMRecord`: `BSAArchive.init(data:)`,
  `Footstep.init(record:)`. A file-reading `init(url:)` only loads the bytes and calls it.
  No clocks, Metal, audio, or engine state.
- Read bytes with `BinaryReader` from `OpenSkyFormatsCore/Binary/`. Do not hand-roll
  offset math on `Data`.
- Return clean Swift types, not a copy of the on-disk struct.
- Fail with `throws` and the family's typed error (`BSAError`, `ESMError`).
- Real files carry mod quirks, and malformed input must not crash the engine. An unknown
  field, block, or variant is skipped and counted, not trapped. A record with many skip
  reasons counts them in a `SkipTally` (`PerkSkipKind` in `Perk.swift` is the model), so a
  test can assert on what was skipped.
- Types are `nonisolated public` and `Sendable`, with an explicit `public init(...)` where
  another module builds them (`writing-engine-code` skill, Swift conventions).

Comments stay short (root `AGENTS.md`, Writing style). The file header says what the format
is in a line or two and links its page, like `Footstep.swift`. A non-obvious byte step gets
a one-line why. The spec links and the evidence go in the page, not in the code.

## 4. Test it

- Build fixtures in code in the family's folder of the shared testing library,
  `src/Tests/OpenSkyFormatsTesting/<Family>/`.
  An extracted game file is never a fixture, not even a tiny one, and not a cut-down copy
  of a mod file.
- Put the suite in `src/Tests/OpenSkyFormats<Family>Tests/<Format>/` with
  `@Suite(.tags(.parser))`. `tools/lint/test-tags.sh` checks the tag. A suite that also builds
  engine state goes in the test target of the highest module it imports (`writing-tests` skill).
- Check the layout on the real install with `make run-cli ARGS=...` or a real-data suite
  under `src/Tests/OpenSkyRealDataTests/Formats/`, run by `make test PLAN=RealData`. A new probe
  becomes an `openskycli` option or subcommand, not throwaway code
  (`probing-real-game-data` skill).

## 5. The docs page

Write or extend `docs/skyrim/formats/<name>.md` in the same commit (`writing-wiki-docs` skill):
the spec and version used, the byte layout, and how the layout was confirmed on the real
install. Cite the spec in the commit body too.
