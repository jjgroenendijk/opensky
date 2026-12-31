---
name: using-outside-sources
description: Decides which third-party sources about Skyrim internals OpenSky may use and how -
  SKSE (scripts, C++ source, co-save), CommonLibSSE, the Address Library, xEdit, nif.xml,
  hkxcmd, OpenMW, Havok reimplementations, mod source code - with a tier for each source, what
  may be taken from it, and the clean-room read through the cleanroom-reader agent, for source
  code built on the game binary and for SkyrimSE.exe itself. Use before reading, citing, or
  taking anything from such a source, when a task asks how SKSE, CommonLibSSE, or the game
  program does something, or when deciding whether a source is allowed.
---

# Using outside sources

What OpenSky does rests on the original Skyrim Special Edition. Copyright protects code and its
structure, not facts or behaviour. So OpenSky may take facts from the sources below, but must never
take code or structure that came from the game binary.
`docs/opensky/decisions/clean-room-sources.md` gives the reasons.

Look for an answer in this order:

1. The game's own files in the install (`probing-real-game-data` skill), and the running reference
   game (`driving-the-running-game` skill).
2. For a file format, the source code of a modding tool (Tier 1), confirmed on the install.
3. A clean-room read of the game program, for a behaviour the first two do not show.

No answer -> leave the behaviour unbuilt, with an open issue. Never fill the gap from a wiki or from
training data.

Two terms:

- An **interop fact** is a value or behaviour visible outside the binary: bytes in a data file,
  a value a script or condition function returns, or what a player can see happen. Example:
  `GetAttackState` returns 2 while the weapon swings.
- **Binary structure** exists only inside `SkyrimSE.exe`: class and field layouts, offsets,
  vtable slots, function addresses, and class names from the binary's RTTI (runtime type
  information), such as `TESObjectREFR`.

A name that appears in a game data file is an interop fact. Havok class names in an HKX file,
record signatures, and Papyrus function names are fine to use.

## Tiers

| Tier | What you may take | Process |
| --- | --- | --- |
| 1 | Interop facts | Cite the source, confirm on the install |
| 2 | Interop facts only, never code logic or names | Clean-room read (below) |
| 3 | Nothing | Do not open it |

| Source | Tier | Notes |
| --- | --- | --- |
| Public wikis | None | Held invented details, and facts about other versions and the 2011 game |
| xEdit `wbDefinitionsTES5.pas`, NifTools `nif.xml`, BSArch notes | 1 | Format specs |
| HKX2Library, DSMapStudio HKX2, hkxparse (MIT) | 1 | `docs/opensky/decisions/havok-behavior-scope.md` |
| OpenMW | 1 | Morrowind engine; its rules may differ from Skyrim |
| SKSE docs and `.psc` script files | 1 | The script interface we must match |
| SKSE co-save (`.skse`) format | 1 | SKSE's own format, read so existing saves load |
| SKSE C++ source (`src/skse64`) | 2 | Source available, not open source |
| CommonLibSSE | 2 | MIT licence, but built from the binary |
| hkxcmd `compat/` | 2 | Built against the Havok SDK |
| `SkyrimSE.exe` | 2 | Only through the `cleanroom-reader` agent; the owner approved this |
| Address Library, offset or RTTI dumps | 3 | Only binary structure |
| Bethesda code, decompiles, leaks, Havok SDK headers | 3 | Root `AGENTS.md`, legal section |
| Skyrim Together source | 3 | Hooks the binary; SKSE's licence accuses it of copyright infringement |

A source not in the table: ask whether its authors wrote it from data files and play
(Tier 1), from the binary (Tier 2), or whether it is the binary's structure itself (Tier 3).
Unsure -> treat it as the higher tier, ask the user, then add the source to the table.

## Tier 1

1. Note the exact page, version, or commit you read.
2. Confirm each fact on the install or in the running game (`probing-real-game-data`,
   `driving-the-running-game`). A source can be wrong.
3. Cite the source in the `docs/` page or the doc comment that holds the fact.

## Tier 2: the clean-room read

The session that writes OpenSky code never reads a Tier 2 source or the game program. The
`cleanroom-reader` agent (`.claude/agents/cleanroom-reader.md`) reads it and returns a prose
description. It edits nothing in the repo, so it cannot collide with the main session's
worktree. So start the read as soon as the question comes up, also while a game, a build, or a test
runs, and go on with work that does not need the answer.

1. Look in the install's data, the reference game, and the Tier 1 sources first. Use a read when
   they do not answer the question.
2. Start the `cleanroom-reader` agent. Run one at a time; put all of a batch's related
   questions in one read. The agent file already holds the reply rules, the sources it may
   use, and its notebook, so the prompt holds only:
   - the questions, numbered;
   - which claims code will be written from first;
   - the `docs/` pages that already describe the behaviour;
   - for a Tier 2 source, the file or folder to read.
3. Check the reply against the rules in the agent file: interop facts only; no code,
   pseudocode, addresses, offsets, or names from the program or source; a "Doc corrections"
   section. A reply that breaks them is thrown away. Do not carry any part of it into the
   repo, and start a new read with a stricter prompt.
   Each claim carries a mark, which the agent file defines. Send back a claim with no mark, or
   one that clashes with a page, a test, or play: "this looks wrong, prove it again" is enough.
   Never ask for the proof or check it, because it is code. Before large or surprising work, start
   a second reader after the first one. Give it the question only, not the first answer, and tell
   it not to open the notebook page for that topic. Then compare the two replies.
   A claim that code will rest on needs `[confirmed]`. For the others, and for every claim that
   shares its proof with a corrected one, start a fresh `cleanroom-reader` that must try to
   disprove the pages. The first reader tends to confirm its own notes.
4. Write the description into the matching `docs/` page. For a source, cite the file and
   commit as "behaviour described from"; a read of the program gets no source paragraph.
   Document every behaviour the read returns, preferably with a diagram
   (`writing-wiki-docs`, "Game behaviour read from the game").
5. Apply every item of the reply's "Doc corrections" in the same docs commit as the new
   behaviour, also on pages the task does not otherwise touch. Go through the list one item
   at a time: edit the page, or tell the user why the item is rejected. The reply lives only
   in the session transcript, so a correction not applied now is lost when the session ends.
6. Implement from the description, in OpenSky's own names and structure.
7. Confirm the behaviour in the reference game, driven through `openskycli reference`
   (`driving-the-running-game`), or keep the claim's `[likely]` or `[unknown]` mark on the page.

The main session may open a Tier 2 source's README, licence, and file list to find the
right file for the prompt. It does not open source files, and it never opens the reader's
analysis database or notebook in `/Volumes/data/opensky-behaviour-read/`, because they hold
decompiled code and addresses.

## Never

- Never paste, translate, or paraphrase line by line any code from a Tier 2 or Tier 3 source.
- Never name an OpenSky type, case, or field after binary structure, such as an RTTI class name
  or a CommonLibSSE enum name. Use OpenSky's own name.
- Never write an offset or address from Tier 2 or Tier 3 into the repo. OpenSky does not share
  the game's memory layout, so these have no use anyway.
- A task that needs binary structure, such as loading SKSE DLL plugins, is out of scope.
  Surface it to the user.

## The one exception: the bridge plugin

`reference/bridge/` is an SKSE plugin that runs inside the Windows reference game, so it
must call CommonLibSSE-NG's API by name. The owner approved this
(`docs/opensky/decisions/reference-bridge.md`). Inside that folder you may read CommonLibSSE-NG's
public headers and call its API. Copy no code from it or from SKSE. Nothing from that
folder enters OpenSky's Swift code except the bridge's JSON state, which holds interop
facts such as the player's position and the hour.
