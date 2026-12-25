---
type: Subsystem
title: Quest journal
description: How OpenSky drives the Quests page of quest_journal.swf from quest state - the row model, the
  misc row, tracking, the data calls, and the journal key.
tags: [engine, ui, menu, swf, quests, journal]
---

# Quest journal

The movie, the alias text, and the page layout are on [the Skyrim page](../../skyrim/ui/journal.md).

The journal shows [quest state](../saves/runtime-state.md) on the Quests page. That
page covers the movie's start-up. This page covers the Quests page and its data.

## What a row shows

The row model has an active list, a completed list, and a selected row. The page lists both:
the open quests first, then the finished ones, the order the movie's own sort gives.
"Nothing selected" is `-1`, the movie's own value, so the model and the list agree without
translation. The selection stops at the ends and does not wrap, like the vanilla title list,
whose `moveSelectionUp` and `moveSelectionDown` stop there.

### Runs of a quest

The rows come from a list of their own, which the quest changes write: one entry per objective of a
run, in the order the objectives joined it. The present run reads everything else from the quest
state. Before a start makes the next run, the list keeps the text data of the old one: its log
entry, its global copies, and its stored alias objects. A quest the list does not know, as in an
older save, comes last. The list is saved in the `QJRN` chunk
([script chunks](../formats/save-script-chunks.md#qjrn-journal-list)). The movie's `instance` field
carries the number of the run.

### Tracked quests

When the game tracks a new quest, and the misc switch behind the "Miscellaneous" row, are
on [quest tracking](../quests/tracking.md). Tracking is saved in the `QTRK` chunk
([world chunks](../formats/save-world-chunks.md)).

items that passed when the last stage was set, one paragraph each. The quest state stores which
items they were, so the page needs no condition context. A state with no stored entry, such as
one from an imported save, shows the highest reached stage that has text.

### Which string table

Measured with `openskycli menu quest-journal --text`, which reads each field from all three
tables.

This follows the general rule: short names in `.strings`, long text in `.dlstrings`
([strings](../core/strings.md)). A plugin that is not localized has its text inline.

## The measured page contract

Measured with `openskycli swf action-run --movie quest_journal.swf`. Its `--dump`, `--dump-class`,
and `--dump-proto` options print a node's properties, a class's prototype, and a node's whole
prototype chain.

OpenSky reads
the page constants from the movie instead of using its own number.

With `openskycli menu quest-journal --objective-state completed` an objective moves from `Normal` to
`Completed`, and with `failed` to `Failed`.

### How the page asks for its data

Read with `openskycli swf action-list --movie quest_journal`. OpenSky opens the Quests tab,
and the tab calls `startPage`.

OpenSky sends the FormID of the model's selected quest twice, because it
also uses the FormID as the row's `instance`.

OpenSky sets `questTargetID` on
open objectives that declare a `QSTA` target: the quest FormID times 65536 plus the
objective index, which an AS2 number holds exactly. The map then opens on that target.

### Coverage

The driven page has 0 faults, 0 unimplemented opcodes, and 0 unhandled invokes of 52, at 1081
display nodes, with no missing name.
`openskycli menu quest-journal --objective-state completed` prints the frame each row
reached.

`_listeners`, `invalidationIntervalID`, `textField`, `width`, and `height` are not gaps. The page
reads them before it sets them, or tests them against `null`, and Flash answers `undefined` too
([AS2 input](as2-input.md)). A row is read back from `EntriesA`, not from the clip.

## Alias text

The text is scanned, not matched with a regular expression, so an unclosed `<` costs nothing.

A tag reads only what the quest stored, so it shows the same name inside and outside the loaded
area. `QuestRuntime` stores the object of each "stores text" alias at the start and at a force: the
base of a reference, or the location. `ActorTemplateResolver.storedNPC` walks the templates of a
rolled actor to the NPC that owns the name.

An alias with a display name shows the text of its message first. `QuestAliasNaming.displayMessage`
reads it, and its own tags are replaced once, so two display names that name each other end.

## Text replacement

A quest that runs from the start of the game stores no copies. Its tags show the value the plugins
give each listed global, until `UpdateCurrentInstanceGlobal` or a new start stores a copy.

## Opening the journal

`J` in world mode opens the journal.

Opening pushes the menu `Journal`, which pauses the world, then starts the movie and switches to
`PAGE_QUEST`. The movie's life cycle calls (`SetPlatform`, `InitExtensions`, `ShowMenu`,
`CloseMenu`) belong to the whole movie and stay with the system menu. Only the page switch and
the data belong to the journal. The journal and the system menu cannot be open together, because
they are the same movie on the renderer's menu layer.

Input goes to the movie first, so the tabs across the top still switch to Stats and System. The
movie owns the selection and asks for the objectives of each quest it highlights. OpenSky reads
the selected row's `formID` back into the model, for the readout and the next open. `Esc` closes.
With no movie loaded, Up and Down still move the model's selection.

## How a stage reaches the page

The whole path from a world event to the page:

```text
use key -> interaction event -> Papyrus OnActivate
-> Quest.SetStage -> quest runtime -> stage fragment
-> Quest.SetObjectiveDisplayed -> quest runtime -> journal rows
```

Stage fragments run through the same per-tick queue as every other script event, so the Papyrus
tick budget limits them. Quest conditions run no bytecode.

A script object property can bind only to a handle that already exists. Quests start when the
session is set up, and cells stream in later. So a lever in a cell can reach its quest through an
automatic `VMAD` property, but only if the quest started first.

## HUD notices

`WorldNoticeText` builds the other world notices ([the Skyrim page](../../skyrim/ui/journal.md)).
Which change shows which text is OpenSky's reading. `openskycli game state hud` lists the shown
notices.

## Quest page layout

OpenSky calls `SetPlayerInfo`
when the menu opens, with the date line and level the Tween menu shows.
