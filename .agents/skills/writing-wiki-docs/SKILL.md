---
name: writing-wiki-docs
description: Writes and updates pages under docs/ - what belongs in a page and what belongs
  in code or git, the plain writing style, LaTeX formulas, page frontmatter, links, and the
  length limit. Use whenever adding, changing, or deleting anything under docs/, and when a page
  you only read holds a formula that is not in LaTeX.
---

# Writing docs

A docs page holds what the code cannot show. Everything else lives somewhere better:

| Content | Where it lives |
| --- | --- |
| Who changed what, when, in which issue or milestone | `git log`, merged PRs, closed issues |
| What a type or function does | Its name, its types, a short doc comment |
| Which tests cover something | The test files. `grep -rl TypeName src/Tests` finds them |
| Milestone acceptance records | The PR or issue that closes the milestone |
| Open work and plans | GitHub issues and milestones |
| Where OpenSky differs from Skyrim | Its `gap` issue only. A page states what the game does |
| Numbers that change with the next commit (counts, timings) | Nowhere. Measure them when needed |
| Facts about this machine that will expire | `docs/opensky/tools/environment.md`, with the date observed |

## What belongs in a page

- **Where a fact comes from.** Spec links, and how a byte layout was confirmed.
- **Why a design was chosen**, when the reason is not visible in the code.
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
name the read or its version. The behaviour stands on its own, and an observation in the reference
game is cited once there is one (gate: `docs-sources.sh`; the decision pages are exempt). Keep a
`[likely]` or `[unknown]` mark from the reply on the page, because without it a guess reads as a
fact.

A Mermaid diagram beside the prose is preferred, not required. A diagram shows a missing
state or branch that prose hides, GitHub renders it, and a diff shows each change. Leave it
out when it adds nothing, such as for a single formula.

[mermaid-diagrams.md](mermaid-diagrams.md) has an example of each type, the mistakes to avoid
when choosing, the syntax traps, and how to check that a diagram renders.

A diagram and the prose share the work; they do not repeat each other. When a diagram shows
the states, events, steps, or branches, the prose does not walk through them again. The prose
keeps what a diagram cannot show well: the formulas, the constants, the worked example, and
why a rule exists. For example, an arrest page draws the states and the events between them,
and its prose gives only the bounty values and one worked arrest. A diagram uses the names of
its page's side: the game's names on a Skyrim page, OpenSky's names on an OpenSky page.

## Formulas

Write each formula in LaTeX, which
[GitHub renders](https://docs.github.com/en/get-started/writing-on-github/working-with-advanced-formatting/writing-mathematical-expressions).
`docs/skyrim/rendering/post-effects.md` is a model page.

When you read or write a page and see a formula in plain text, in a code span, or in a `text` block,
convert every formula on that page to LaTeX in the same PR. This also holds when your task is about
something else, because older pages are only fixed when someone meets them. Change the notation only:
the numbers, the terms, and the conditions stay the same.

- Inline and in a table, use `` $`w = m \cdot a`$ ``. Plain `$` signs let Markdown read `_` and `*`
  inside the formula. A formula too long for its line gets a ```` ```math ```` block.
- Several formulas together go in a table: the term, its formula, and its notes. A bullet that holds
  a formula and its conditions gets too long to read.
- A `|` splits a table cell, also inside a formula. Write `\lvert v \rvert`.
- GitHub does not allow `\operatorname`. Write `\mathrm{clamp}`.
- A bit operation, a field, or a setting stays code: `code & 3`, `DNAM`.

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
> version 104. Every vanilla archive holds version 105.

The bad version gives history, repeats the code, lists tests, and gives a timing that will
change. The good version gives facts and how they were confirmed.

## Two sides

The docs have two sides. `docs/skyrim/` holds what the game does. `docs/opensky/` holds how
OpenSky does it. Every page belongs to exactly one side, in one area: `docs/<side>/<area>/<topic>.md`.
The two halves of one topic sit at matching paths, such as `skyrim/combat/blocking.md` and
`opensky/combat/blocking.md`. [layout.md](layout.md) lists the areas and the page type of each.

- A Skyrim page describes only the game: rules, formulas, constants, game settings, timings, a
  worked example, and diagrams, in the game's own names. It names no OpenSky module, type, or
  file (gate: `docs-sides.sh`).
- An OpenSky page describes how OpenSky works and links to its Skyrim half.
- A page that would mix both sides becomes two pages.
- Values chosen without a source stay on the OpenSky side.

## Page shape

`docs/skyrim/formats/bsa.md` is a model page: a spec citation, byte layout tables, and what was
confirmed on the real install. Its frontmatter and opening look like this:

```markdown
---
type: File Format
title: BSA Archive
description: On-disk layout of Skyrim SE .bsa archives.
---

# BSA archive

One or two sentences: what this is.

Reference: <spec link>. All integers are little-endian.

## Header

Byte layout table, then what was confirmed on the real install.
```

- Frontmatter needs `type`, `title`, and `description`. `tags` is optional. The type follows
  from the side and area ([layout.md](layout.md)). Do not add a `timestamp`; git records
  dates.
- Inside `docs/`, link relative to the page: from `docs/skyrim/combat/`, write
  `[BSA](../formats/bsa.md)`. Never start a link with `/`: GitHub reads it as the
  repository root, so the link breaks there. Outside `docs/`, use a repository path:
  `docs/skyrim/formats/bsa.md`.
- Write a record or field signature in backticks: `` `NPC_ WNAM` ``. Without them,
  markdownlint reads the underscore as emphasis (rule MD037).

## Checks

`make check` checks Markdown style (`make format-check`), links (`tools/lint/docs-links.sh`),
page length (`tools/lint/docs-length.sh`), the two sides (`tools/lint/docs-sides.sh`), and read
notes (`tools/lint/docs-sources.sh`). Split
a page over the limit by topic, or cut it; do not raise the limit.
