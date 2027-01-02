# AGENTS.md — OpenSky

OpenSky is a clean-room reimplementation of the Skyrim Special Edition engine (Bethesda
Creation Engine, Gamebryo lineage) for macOS in Swift and Metal 4. It loads a user's own,
legally-owned install from disk and runs it. Trade-offs resolve in this order: legal
cleanliness, correctness, native feel, performance, feature completeness.

This file holds what applies to every task; skills hold the rest, a folder's rules included.
A rule a machine checks is one line naming its gate (`docs/opensky/tools/agent-instructions.md`).
A change to layout, tooling, or conventions updates the matching file in the same commit.

## Legal & IP boundary — non-negotiable

Located in the Netherlands. EU Software Directive 2009/24/EC (arts. 5-6) and the Dutch
Auteurswet permit reverse-engineering a program you lawfully own for interoperability.
Reversing formats is fine. Redistributing Bethesda content or code is not. Therefore:

- NEVER commit game content: no archive, plugin, mesh, texture, animation, script, audio, or
  anything extracted from the install, not even as a test fixture.
- NEVER copy Bethesda code: no decompiled, disassembled, or leaked source, and no code,
  offsets, layouts, or binary class names from SKSE, CommonLibSSE, or other projects built on
  the game binary. Their facts and behaviour are fine through the clean-room read in the
  `using-outside-sources` skill. No gate can check this; it is on you.
- A rendered frame embeds the user's assets, so a capture is game content: it goes to `.logs/`.
  The exception is a launcher screenshot with no game frame, `docs/images/launcher-*.png`.
- The game install is read-only input: located at runtime, never bundled, cached into the
  repo, or copied into build output.
- About to add a binary blob -> stop, ask. A task that seems to need game data in the repo
  -> do not; surface the conflict. Gate for the first and third rule: `no-game-content.sh`.

## Gotchas

- The repo sits on a case-insensitive APFS volume: a case-only rename needs `git mv`.
- Xcode 27 ships without the Metal Toolchain; `make bootstrap` downloads it once.
- In `src/Sources/`, `OpenSky/` is app-only, `OpenSkyPhone/` iPhone-only
  (`docs/opensky/decisions/ios-app.md`), `OpenSkyCLI/` CLI-only, and each other folder,
  `OpenSkyShaders/` too, a package module (gate: `cli-boundary.sh`). A folder is named after its
  target; only `openskycli` and the bundle IDs are lowercase, because macOS keys grants to them.
- Build in a linked worktree, one per issue. Two sessions in one checkout share one build
  tree, and two builds into one tree collide in xcodebuild's build database.
- Every build goes through `make`, in a background shell, so it uses the shared build tree and cache
  (`docs/opensky/tools/build-system.md`). `#filePath` reads `/^src/...`; find the checkout at
  runtime.
- Facts that expire (CI status, permissions, blocked hosts) live in
  `docs/opensky/tools/environment.md` with their date. Check it before fighting an odd failure.

## Environment & tech stack

- Metal 4 only. No OpenGL, no MoltenVK, no abstraction layer over another API.
- macOS 26+, Xcode 27, Apple Silicon only. Swift 6 mode, the same Swift locally and in CI
  (gate: `tools/lint/swift-baseline.sh`). C interop only behind a Swift interface.
- The game data root is a setting, never a constant; missing -> fail loud. The default probe
  is `~/Library/Application Support/Steam/steamapps/common/Skyrim Special Edition/`, and on
  this machine `/Volumes/data/steam/steamapps/`.
- Dependencies: the standard library and Apple frameworks first, then SwiftPM packages. Record
  each new one and its reason in `docs/opensky/decisions/`; its license must allow redistribution.
- Helper Python runs through uv, which picks the version and the packages:
  `uv run --python 3.14 --with pillow script.py`. Install a missing tool with brew or uv
  instead of working around it.

## Where things live

- `src/` holds the package, project, and `src/config/` (build settings, test plans). Anything
  that grows stays outside it: Xcode reads every file under `src/` at each build start.
- `docs/opensky/tools/modules.md` gives each module's layer and the import rules; read it before
  adding either. `reference/` holds the developer-only reference-game tooling.
- Run output goes to `.logs/<script>/<UTC timestamp>/`; link the run directory, never a loose
  file. Skills live in `.agents/skills/` (gate: `tools/lint/agent-files.sh`).

## Architecture

`docs/opensky/core/architecture.md` explains the six styles, each with an example. When you add
code:

- A feature uses another only through its `Interface` module (gate: `module-graph.sh`).
- Parsers and game rules are pure, values in and values out, inside a thin shell for files,
  clocks, Metal, audio, and UI (gates: `deterministic-rules.sh`, `syntax-rules.sh`).
- Reach the outside world through a protocol (a port), so a test can pass a fake.
- Game logic goes in a coordinator in its feature module, not in `GameViewController`
  (`syntax-rules.sh`).
- Change a data layout for speed only after a measurement shows the cost.
- Simulation runs on the main actor, in a fixed order, without `await`; file work runs off it
  (`docs/opensky/decisions/concurrency.md`; `syntax-rules.sh`).

## Build, run, test

`make help` lists every target. `make fix` before committing; `make check` is the same gate without
writes, and CI runs it. `make install` refreshes `/Applications/OpenSky.app` after rendering work,
because the user checks progress there. A run costs minutes: make every edit, run one check, and fix
everything it reports at once. CI runs the whole unit plan on every push to a pull request; locally,
run the smallest plan that covers the change (`testing-and-verifying` skill) and record it in the
commit's `Tests:` section. A green build does not prove a triangle appeared. Unit-test every parser
and math routine with synthetic fixtures built in code.

## Open work, docs, and checking a behaviour

- Open work lives in GitHub issues and milestones (`starting-roadmap-work` skill).
- `docs/` holds only what the code cannot show, including every behaviour read from the game
  (`writing-wiki-docs` skill).
- A formula in `docs/` is LaTeX. On a page you read or write, convert each one that is not
  (`writing-wiki-docs` skill).
- `docs/skyrim/` holds what the game does, in the game's own names, and never names OpenSky code.
  `docs/opensky/` holds how OpenSky does it. A topic with both gets one page on each side, at
  matching paths (gate: `docs-sides.sh`).
- A new subsystem or visible behaviour gets an `openskycli game` command that sets it and a
  `state` read that shows it, in the same milestone (`driving-the-running-game` skill).

## Code quality

If a machine can check a rule, a machine checks it: a new check is a script in `tools/lint/`
with a self-check, and `make check` and CI run it with no other edit. Fix a finding; never
disable a rule. Size code to the limits in `tools/lint/.swiftlint.yml` while writing, not after
a failed `make fix`. Split a file at the 600-line warning, to below 600; `file-length.sh` fails
one over 800. `docs/opensky/tools/agent-instructions.md` lists every gate and what it checks.

## Writing style (agent output, docs, comments, commit bodies)

Write for young, capable students who learn English as a second language: short sentences
with one idea each, common words, and a technical term explained when it first appears. No
aphorisms, idioms, clever phrases, filler, hedging, or emojis. Prefer an example. Quote code
symbols and error strings verbatim. Use `[ERROR]`, `[WARNING]`, and `[INFO]` tags, unnumbered
headings, and British spelling ("colour"); names from Apple, Havok, and the game keep theirs.

Code documents itself through names and types. A comment holds only the why the code cannot
show: at most about 3 lines on a declaration, no history ("was", issue numbers), and no
restating of names. A format fact gets one line and a link to its `docs/skyrim/formats/` page.

Text for readers outside the repo, such as a README or a PR body, states plain facts. It avoids
the patterns on Wikipedia's "Signs of AI writing" page: lists of three, "not X, but Y" lines,
slogan fragments, grand headings, and words such as showcase, crucial, and seamless.

## How agents work here

- What Skyrim does comes from the original game: its files, the running reference game, or a
  clean-room read. Modding tools such as xEdit and nif.xml help with formats, and each fact is
  confirmed on the install. Never use a public wiki: they held invented details and facts about the
  older 2011 game. Training data is confidently wrong too (`using-outside-sources` skill). No
  answer -> leave it unbuilt, with an open issue.
- A gap in the area you work on (a shader term, a record field): check the area for more, and
  build them all in the same PR, listed in its body. Its neighbours were usually never built.
- Each of these becomes its own GitHub issue, and an issue body states intent with no file
  paths or code (`starting-roadmap-work` skill):
  - a pre-existing bug, labelled `bug`, with how to reproduce it;
  - a difference from Skyrim, labelled `gap`; search the open ones first and add to a match.
    No page in `docs/` describes the difference, because a written difference reads as
    settled and stays after the fix;
  - a performance idea, labelled `performance`, the title stating the win.
  Fix each bug and gap you file in the same PR, in its own commit; a performance idea waits
  for its own PR.
- A value chosen without a source gets a row in `docs/opensky/unverified-values.md`.
- Do the whole task in the main session, code searches and web lookups included: no Explore,
  Plan, general-purpose, or web-fetch agent. Parallel agents have collided in one worktree,
  and a second-hand summary of a source has been wrong. The one exception is the clean-room
  read through the `cleanroom-reader` agent (`using-outside-sources`).

## Skills — load before the matching work

| Skill | Load it when |
| --- | --- |
| `starting-roadmap-work` | Choosing the next item, starting or closing an issue, or closing a milestone |
| `committing-and-landing-work` | Committing, pushing, or opening and merging a pull request |
| `writing-engine-code` | Adding, moving, or splitting Swift or Metal code under `src/Sources`, or one edit across many files |
| `writing-tests` | Adding, moving, or fixing a test, fixture, fake, or tag under `src/Tests` |
| `implementing-format-parsers` | Adding or changing any file format parser |
| `writing-wiki-docs` | Adding or materially changing anything under `docs/`, or meeting a formula there that is not LaTeX |
| `probing-real-game-data` | Running engine code against the real Skyrim SE install |
| `developing-cli-commands` | Adding or changing an `openskycli` command, option, or help text |
| `driving-the-running-game` | Driving the live app with `openskycli game`, or the reference game with `openskycli reference`, or changing `reference/` |
| `testing-and-verifying` | Running any test, build check, or verification, and before pushing |
| `using-outside-sources` | Reading or taking anything from SKSE, CommonLibSSE, xEdit, nif.xml, OpenMW, or another third-party source |
| `writing-agent-instructions` | Adding, editing, or reviewing an `AGENTS.md`, skill, or memory, or learning a new rule |
