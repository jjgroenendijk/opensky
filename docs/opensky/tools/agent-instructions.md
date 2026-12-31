---
type: Tool
title: Agent instructions and their gates
description: Which rules in the agent files and skills a machine checks, the gate that checks
  each one, the rules that stay as text with their reason, and the line counts.
tags: [tool, agents, skills, lint]
---

# Agent instructions and their gates

The root `AGENTS.md`, the skills in `.agents/skills/`, and the agents in `.claude/agents/`
hold the rules an agent follows. A rule that a machine checks is written
there once, in one line that names its gate. A gate is a check that fails the run: a script
in `tools/lint/` or `tools/format/`, a SwiftLint rule, a structural rule, or the compiler.
`make check` and CI run every gate. The text keeps only what no gate can hold, and the reason for it.

A rule written twice is read once, and a long file is skimmed. The rule that matters most,
the legal boundary, is then read less.

## Rules a gate holds

| Rule | Gate |
| --- | --- |
| No game content, no capture, and no wiki page in git | `tools/lint/no-game-content.sh` |
| App-only code stays in `OpenSky/`, CLI-only code in `OpenSkyCLI/` | `tools/lint/cli-boundary.sh` |
| A feature uses another only through its `Interface` module; no import of a higher layer | `tools/lint/module-graph.sh` |
| The port fakes match `OpenSkySessionInterface`; `make fakes` writes them | `tools/lint/fakes.sh` |
| Swift 6 mode, the same Swift locally and in CI | `tools/lint/swift-baseline.sh` |
| `any X`, `internal` imports, `unsafe` marks | `tools/lint/language-rules.sh` and the compiler |
| No `try?` outside `removeItem` and `close`; typed errors | `tools/lint/error-handling.sh` |
| A condition context carries its function registry; no function takes both apart | `tools/lint/condition-context.sh` |
| No system random source, clock, mutable static, or singleton in game rules | `tools/lint/deterministic-rules.sh` |
| No `@unchecked Sendable`, `Task.detached`, or new `DispatchQueue` | `tools/lint/syntax-rules.sh` `unchecked_sendable`, `detached_task`, and the queue rules |
| No `GameViewController+X.swift` file; no late setter or connection step | `tools/lint/syntax-rules.sh` `game_view_controller_extension`, `late_setter_method`, `late_attached_world`, `connection_step_type` |
| Ports and adapters | `tools/lint/app-architecture.sh`, `tools/lint/adapter-rules.sh`, `tools/lint/syntax-rules.sh` |
| Architecture styles and the `openskycli gaps` registries: one rule per structure, on the syntax tree | `tools/lint/syntax-rules.sh` |
| A native or condition function that only answers a constant names itself: a deviation, a failure, or `Matches the game:` | `tools/lint/syntax-rules.sh` `unnamed_native_stub`, `unnamed_condition_stub` |
| Records read through the whole load order | `tools/lint/load-order-only.sh` |
| A file stays under 800 lines | `tools/lint/file-length.sh` and the pre-commit hook |
| A comment block stays under 7 lines; no suppression; no duplicated code | `tools/lint/comment-length.sh`, `no-suppressions.sh`, `duplicates.sh` |
| A module stays under its size limit | `tools/lint/module-size.sh` |
| A real-data suite lives in `OpenSkyRealDataTests` | `tools/lint/realdata-plan.sh` |
| `UnitTests` lists every unit bundle; no UI bundle beside a hosted one | `tools/lint/test-plans.sh` |
| Test tags, `.unlessPlanSkips`, and a `.disabled` trait that names an issue | `tools/lint/test-tags.sh` |
| Random test order, no `.serialized` | `tools/lint/test-order.sh` |
| A doc or script names only make targets that exist | `tools/lint/make-targets.sh` |
| Docs links are relative, resolve, and pages stay short | `tools/lint/docs-links.sh`, `tools/lint/docs-length.sh` |
| Docs sit in `docs/skyrim/` or `docs/opensky/` by the layout, with the page type of its area; a Skyrim page names no OpenSky code | `tools/lint/docs-sides.sh` (game names that match a type go in `docs-sides-exceptions.txt`) |
| A docs page outside the decision pages says how the game program was read, nor the date or build of that read | `tools/lint/docs-sources.sh` |
| Only the root `AGENTS.md` exists, with its `CLAUDE.md` link; skills keep their format | `tools/lint/agent-files.sh` |
| The Rust code passes clippy with strict rules, and its tests | `tools/lint/rust.sh` |
| Formatting of Swift, Metal, C++, Rust, and Markdown | `make format-check` (`tools/format/`) |

## Rules only the text holds

No gate can check these, so the text states each one with its reason:

- The legal boundary: no copied Bethesda or SKSE code. Code from memory looks like any other
  code, so no script can find it.
- Where things live, and which document or skill to read before a kind of work.
- How to work: one issue per branch and PR, one build after a batch of edits, the smallest
  test plan that covers the change, and an issue for each bug, gap, or performance idea found.
- Build in a linked worktree, one per issue (`testing-and-verifying` skill). Two builds into
  one build tree collide, and no lock stops them.
- A new check with findings across the tree lands in slices: a report with its count, then
  the fixes per module, then the gate once the count on `main` is zero (`starting-roadmap-work`
  and `committing-and-landing-work` skills). Measured 2026-11-08: one PR that added a gate and
  fixed the whole tree was open 13.5 hours, with 8 CI runs, 7 of them failed.
- The writing style, and what a comment may hold.
