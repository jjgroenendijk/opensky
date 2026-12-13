---
name: writing-wiki-docs
description: Writes and updates pages under docs/ - what belongs in a page and what belongs
  in code or git, the plain writing style, page frontmatter, links, and the length limit.
  Use whenever adding, changing, or deleting anything under docs/.
---

# Writing docs

A docs page holds what the code cannot show. Everything else lives somewhere better:

| Content | Where it lives |
| --- | --- |
| Who changed what, when, in which issue or milestone | `git log`, merged PRs, closed issues |
| What a type or function does | Its name, its types, a short doc comment |
| Which tests cover something | The test files. `grep -rl TypeName Tests` finds them |
| Milestone acceptance records | The PR or issue that closes the milestone |
| Open work and plans | GitHub issues and milestones |
| Numbers that change with the next commit (counts, timings) | Nowhere. Measure them when needed |
| Facts about this machine that will expire | `docs/tools/environment.md`, with the date observed |

## What belongs in a page

- **Where a fact comes from.** Spec links, and how a byte layout was confirmed.
- **Why a design was chosen**, when the reason is not visible in the code.
- **Where OpenSky differs from the original game**, and why. Each such difference also
  has a GitHub issue (root `AGENTS.md`, How agents work here); the page explains it, the
  issue tracks closing it.
- **How several subsystems work together**, when no single file shows it.
- **How to use the tools and the build.**

Keep every reverse-engineered fact and every spec citation. They are expensive to find
again. If a fact is only about one parser or type, put it in a doc comment there instead.

## Game behaviour read from the game

Every behaviour learned from the game goes into a `docs/` page: from the reference game, a
clean-room read, or a probe of the install. It cost real work to find, and an issue body or
a chat reply is lost once the work moves on. Write down its formulas, constants, and a
worked example. It lands in its own docs-only commit, before the code that uses it, even
for a single issue.

Behaviour from a clean-room read of the game program gets no source paragraph: the page does not
name the read, its version, or that the rule is still unconfirmed. The behaviour stands on its
own, and an observation in the reference game is cited once there is one.

A Mermaid diagram beside the prose is preferred, not required. A diagram shows a missing
state or branch that prose hides, GitHub renders it, and a diff shows each change. Leave it
out when it adds nothing, such as for a single formula. When you draw one, pick it by what the
information is about:

| The information | Diagram |
| --- | --- |
| One thing in one state at a time, moved by events: an actor, a menu, a quest stage | `stateDiagram-v2` |
| Several parts that pass messages or events in a fixed order | `sequenceDiagram` |
| A procedure, a check list, or a formula with branches | `flowchart TD` |
| Records and the links between them | `erDiagram` |
| How a value changes with one input: a falloff, a cap, a ramp | `xychart-beta` |
| Timers and waits that overlap in time | `gantt` |
| Rules from a mix of inputs, with no order and no flow | A table, not a diagram |

[mermaid-diagrams.md](mermaid-diagrams.md) has an example of each type, the mistakes to avoid
when choosing, the syntax traps, and how to check that a diagram renders.

A diagram and the prose share the work; they do not repeat each other. When a diagram shows
the states, events, steps, or branches, the prose does not walk through them again. The prose
keeps what a diagram cannot show well: the formulas, the constants, the worked example, and
why a rule exists. For example, an arrest page draws the states and the events between them,
and its prose gives only the bounty values and one worked arrest. Use OpenSky's own names in
the diagram.

## Writing style

Use the writing style in the root `AGENTS.md`. A docs page adds one rule: no
`## Contents` list, because the headings are enough.

Bad:

> Issue #104 (M2.1, item 2.1.3) added `BSAArchive.open(url:)`, which reads the header and
> then calls `readFolderRecords()`. `BSAArchiveTests` covers it. Opening all vanilla
> archives takes 378 ms in Debug.

Good:

> Skyrim SE uses BSA version 105. Each folder record is 24 bytes. The original Skyrim used
> version 104, with 16-byte folder records and zlib compression. OpenSky does not read
> version 104. Source: the UESP page "Skyrim Mod:Archive File Format".

The bad version gives history, repeats the code, lists tests, and gives a timing that will
change. The good version gives facts and their source.

## Page shape

`docs/formats/bsa.md` is a model page: a spec citation, byte layout tables, and what was
confirmed on the real install. Its frontmatter and opening look like this:

```markdown
---
type: File Format
title: BSA Archive
description: On-disk layout of Skyrim SE .bsa archives and how OpenSky reads them.
---

# BSA archive

One or two sentences: what this is.

Reference: <spec link>. All integers are little-endian.

## Header

Byte layout table, then what was confirmed on the real install.
```

- Frontmatter needs `type`, `title`, and `description`. `tags` is optional. Do not add a
  `timestamp`; git records dates.
- Group pages by folder: `formats/`, `engine/`, `rendering/`, `decisions/`, `tools/`.
- Inside `docs/`, link relative to the page: from `docs/engine/`, write
  `[BSA](../formats/bsa.md)`. Never start a link with `/`: GitHub reads it as the
  repository root, so the link breaks there. Outside `docs/`, use a repository path:
  `docs/formats/bsa.md`.
- Write a record or field signature in backticks: `` `NPC_ WNAM` ``. Without them,
  markdownlint reads the underscore as emphasis (rule MD037).

## Checks

`make check` and CI run these:

- `make format-check`: Markdown style.
- `tools/lint/docs-links.sh`: every link inside `docs/` is relative and points at a file
  that exists.
- `tools/lint/docs-length.sh`: no page is longer than `DOCS_MAX_LINES` in the `Makefile`. A
  page over the limit is split by topic, or cut. Do not raise the limit.
