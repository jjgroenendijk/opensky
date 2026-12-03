---
type: Subsystem
title: Quest journal
description: The Quests and Stats pages of the vanilla quest_journal.swf driven from quest
  state - which quests and objectives show, tracked quests, the misc row, the measured AS2
  contract, the misc stats, alias text, and the journal key.
tags: [engine, ui, menu, swf, quests, journal]
---

# Quest journal

The journal shows [quest state](runtime-state.md) on the Quests page of Skyrim's own
`Interface\quest_journal.swf`. The same movie is the [system menu](system-menu.md). That
page covers the movie's start-up. This page covers the Quests page and its data.

## What a row shows

The row model has an active list, a completed list, and a selected row. The page lists both:
the running quests first, then the finished ones, the order the movie's own sort gives.
"Nothing selected" is `-1`, the movie's own value, so the model and the list agree without
translation. The selection stops at the ends and does not wrap, like the vanilla title list,
whose `moveSelectionUp` and `moveSelectionDown` stop there.

Two record facts decide what shows:

- A quest is listed only when its `DNAM` type is not 0. Type 0 keeps a quest out of the journal
  ([quest records](../formats/quest-records.md)). Vanilla always runs many type-0 controller
  quests, so without this filter the page would be a list of script hosts.
- An objective shows only while one of its three display flags is set. `SetObjectiveDisplayed`
  controls exactly that. If several flags are set, failed wins over completed, and completed
  wins over displayed.
- An objective whose `FNAM` has the ORed-with-previous flag is an alternative to the one before
  it. Its text starts with `sOr`, "OR", on the page and in the HUD notice.

A quest can be on both lists. `CompleteQuest()` marks a quest complete but does not stop it.
The page then lists it once, as finished. A
quest a Fail Quest stage item failed leaves the active list and is listed with the completed ones,
marked failed ([quest state](quest-state.md#stage-items)).

Running misc quests (type 6) share one row at the end of the active list, as in the game. Its
objectives are the open objectives of all of them, and each keeps its own quest. The movie
builds that row itself in `onQuestsDataComplete`: text `$MISCELLANEOUS`, FormID 0, and type 0.
Completed misc quests stay separate rows on the completed list; OpenSky did not confirm how the
game lists them.

### Tracked quests

A tracked quest is "active" in the movie's words, and its open objectives use the `Active`
frame. When the game tracks a new quest, and the misc switch behind the "Miscellaneous" row, are
on [quest tracking](quest-tracking.md). Tracking is saved in the `QTRK` chunk
([world chunks](../formats/opensky-save-world-chunks.md)).

The description is the newest log entry only: "Only the most recent log entry is displayed"
([Quest Stages Tab](https://ck.uesp.net/wiki/Quest_Stages_Tab)). It is the `CNAM` text of the
items that passed when the last stage was set, one paragraph each. The quest state stores which
items they were, so the page needs no condition context. A state with no stored entry, such as
one from an imported save, shows the highest reached stage that has text.

### Which string table

Measured with `openskycli menu quest-journal --text`, which reads each field from all three
tables. On vanilla `Skyrim.esm`, exactly one table answers per field:

| Field | Table |
| --- | --- |
| Quest `FULL` | `.strings` |
| Objective `NNAM` | `.strings` |
| Stage `CNAM` journal text | `.dlstrings` |

This follows the general rule: short names in `.strings`, long text in `.dlstrings`
([strings](../formats/strings.md)). A plugin that is not localized has its text inline.

## The measured page contract

Measured with `openskycli swf action-run --movie quest_journal.swf`. Its `--dump`, `--dump-class`,
and `--dump-proto` options print a node's properties, a class's prototype, and a node's whole
prototype chain.

The page is `/QuestJournalFader/Menu_mc/QuestsFader/Page_mc`, class `QuestsPage`:

| Node | Class | Role |
| --- | --- | --- |
| `TitleList_mc/List_mc` | `QuestTitleList` | The quest rows |
| `objectiveList` | `ObjectiveScrollingList` | The chosen quest's objectives |
| `questTitleText` | edit text | The chosen quest's name |
| `questDescriptionText` | edit text | Its journal text |
| `questTitleEndpieces` | clip | Decoration, one frame label per quest type |
| `NoQuestsText` | edit text | Shown instead of a list when there are no quests |

`QuestJournalBase` defines `PAGE_QUEST = 0`, `PAGE_STATS = 1`, `PAGE_SYSTEM = 2`. OpenSky reads
the constant from the movie instead of using its own number.

Both lists share one list base. Its prototype chain holds the contract:

- `EntriesA` holds the rows. `entryList` is its accessor.
- `iSelectedIndex` holds the selection, `-1` for none.
- `InvalidateData()` rebuilds the visible entry clips from the rows, and resets the selection to
  `-1`. So the selection is written after the rebuild, never before.
- `ClearList()` hides extra entry clips. `InvalidateData` only touches as many clips as there are
  rows. So a list that becomes empty keeps showing the old quest's first line until `ClearList`
  hides it.

Row fields are the names the movie's own code uses, checked by driving them:

| Row | Fields |
| --- | --- |
| Quest title | `text`, `formID`, `instance`, `type`, `completed`, `active`, `description` |
| Objective | `text`, `formID`, `instance`, `completed`, `failed`, `active`, `questTargetID` |

`text` is what the list base's `SetEntryText` draws. The System page's `SystemCategoriesList`
fills the same field in this movie, which confirms the name.

An objective entry clip stops on one of these frame labels: `Normal`, `NormalSelected`,
`Completed`, `CompletedSelected`, `Failed`, `FailedSelected`, `Active`, `ActiveSelected`,
`None`. With `openskycli menu quest-journal --objective-state completed` it moves from `Normal` to
`Completed`, and with `failed` to `Failed`. That confirms `completed` and `failed`. `active`
marks an open objective of a tracked quest.

`questTitleEndpieces` has one frame label per quest type. The movie's `onQuestHighlight` picks
the label from its own table, indexed by the row's `type`, which is the QUST `DNAM` type:

| Type | Frame |
| --- | --- |
| 0 none, 8 side quest | `Misc` |
| 1 main | `Main` |
| 2, 3, 4, 5 | `MagesGuild`, `ThievesGuild`, `DarkBrotherhood`, `Companion` |
| 6 miscellaneous | `Favor` |
| 7 daedric | `Daedric` |
| 9 civil war | `CivilWar` |
| 10, 11 | `DLC01`, `DLC02` |

A type the movie does not know uses `Misc`.

### How the page asks for its data

The page asks the engine for its data; the engine never writes the lists or the text fields.
Read with `openskycli swf action-list --movie quest_journal`:

```mermaid
sequenceDiagram
    participant Page as QuestsPage
    participant Engine as OpenSky
    Page->>Engine: RequestQuestsData(TitleList)
    Engine->>Page: fill the title list's rows
    Engine->>Page: onQuestsDataComplete(formID, instance, misc row, misc active, show on map)
    Page->>Page: add the misc row and the divider, sort, write capitals
    Page->>Page: select the saved quest, onQuestHighlight
    Page->>Engine: RequestObjectivesData()
    Engine->>Page: set objectives on the selected row
    Page->>Page: title, description, objectives, layout
```

- `startPage` sends `RequestQuestsData` once per open, while `bUpdated` is false. A tab change
  calls `startPage`; OpenSky calls it when the journal opens on the Quests page.
- The answer goes through `GameDelegate`'s callback with five values. The first two name the
  quest to select: OpenSky sends the FormID of the model's selected quest twice, because it
  also uses the FormID as the row's `instance`. The third adds the misc row and sets
  `bHasMiscQuests`. The fourth is the misc switch, which the row shows as its `active`. The
  fifth, `bAllowShowOnMap`, enables the "Show on map" button.
- `onQuestHighlight` sends `RequestObjectivesData` with no arguments when the highlighted row
  has no `objectives`, and reads them straight after the call. The engine finds the row through
  the title list's selection. FormID 0 is the misc row.

The page makes three more calls to the engine:

- `ToggleQuestActiveStatus(formID, instance)` asks to flip tracking of the selected quest. The
  answer is the new state, which the movie writes into the row's `active`.
- On the misc row, the movie flips the row's `active` itself and sends it with
  `ToggleShowMiscObjectives(active)` ([quest tracking](quest-tracking.md#the-misc-switch)).
- "Show on map" closes the menu and calls `ShowTargetOnMap(questTargetID)` with the selected
  objective's `questTargetID`. A row without that field offers no button. OpenSky sets it on
  open objectives that declare a `QSTA` target: the quest FormID times 65536 plus the
  objective index, which an AS2 number holds exactly. The map then opens on that target.

### Coverage

The driven page has 0 faults, 0 unimplemented opcodes, and 0 unhandled invokes of 52, at 1081
display nodes, with no missing name. An objective row shows its status through its own
frame: `ObjectiveScrollingList` sends the clip to `Active`, `Completed`, `Failed`, or `Normal`
from the row's `active`, `completed`, and `failed` fields, and adds `Selected` on the selected
row. `openskycli menu quest-journal --objective-state completed` prints the frame each row
reached.

`_listeners`, `invalidationIntervalID`, `textField`, `width`, and `height` are not gaps. The page
reads them before it sets them, or tests them against `null`, and Flash answers `undefined` too
([AS2 input](as2-input.md)). A row is read back from `EntriesA`, not from the clip.

## Alias text

Journal text has placeholders that name one of the quest's aliases. The engine replaces each
with the name of whatever fills the alias. The form is measured: `<Alias=QuestNameLocation>`
appears verbatim in the resolved vanilla strings. The Creation Kit documents the same family
under [text replacement](https://ck.uesp.net/wiki/Text_Replacement): `<Alias=AliasName>` is
"the name of the object filling the alias".

A dotted qualifier picks which word about the filling actor to show. `<Alias.ShortName=...>`
shows the base's `SHRT` short name; an empty or missing `SHRT` gives the full name
([actors](../formats/actors.md)). `Race` shows the race name. The other qualifiers are below.

The text is scanned, not matched with a regular expression, so an unclosed `<` costs nothing. A
tag whose alias has no fill shows `sInvalidTagString`, "[...]" in the vanilla text, as the wiki
says for an unfilled alias. A tag of a family OpenSky does not read stays exactly as written.

The game does not look at the reference when it shows the text. An alias with the "stores
text" flag stores its object ([alias flags](quest-flags.md#alias-flags)), and the tag reads that
stored object:

1. `<Alias=Player>` names the player's base.
2. With no qualifier, a reference alias with an `ALDN` shows the display name text below, with
   the stored object as `<BaseName>`. It does so even when nothing is stored.
3. Otherwise the stored object gives the text for the qualifier, or its `FULL`.
4. Else the tag shows `sInvalidTagString`.

So the text is the same whether the fill is loaded or not. After the alias empties, the tag
still shows the old object until the run ends or a force stores a new one. A filled alias
without "stores text" and without `ALDN` shows "[...]".

OpenSky names a "stores text" alias by its stored base object. Any other alias is named through
the loaded cells: the alias's reference, then that reference's name. So such a fill outside the
loaded area shows the invalid-tag text.

## Display names

A reference in an alias with an `ALDN` (a `MESG` record) or flag `0x4000` carries a display
name: the `MESG`, the quest, and the run ([alias flags](quest-flags.md#alias-flags) says when
it is set and removed). Nothing is resolved when it is set. The text is built the first time the
name is shown, then cached:

1. Take the `MESG` `FULL` as written. Without a `MESG` (only `0x4000`), take the base object's
   `FULL`.
2. Replace `<BaseName>` with the `FULL` of the reference's base object.
3. Replace the quest's tags (`<Alias=...>`, `<Global=...>`, and the others) with that run's
   stored data.
4. For a tempered item, whose health is above 0 and not 1.0, add the quality word with the format
   "%s (%s)". The word comes from the weapon or armour tempering names, by the same health
   thresholds.

The cache is cleared when the name is bound to a new run, when `ForceRefTo` or `ForceLocationTo`
fills a "stores text" alias of the quest, when `UpdateCurrentInstanceGlobal` runs on the quest,
and when the item's health changes. The first two refresh every reference in the quest's aliases
that have an `ALDN` or `0x4000`. Otherwise the text stays as first built.

Every place that asks a reference for its name uses the display name: the crosshair prompt for
every base type, the subtitle speaker name, the enemy health bar, the inventory, container,
barter, and favourites lists, the item card, enchanting, and combat notices. A reference in a
container with no name of its own takes the name of the inventory entry linked to it, and the
entry reads the name of its reference. The compass and map markers show no display names.

Example: the `MESG` `FULL` is "<Alias=Boss>'s <BaseName>". An iron sword is in alias Key, which
has the `ALDN`. Alias Boss stores text and stored the NPC "Krev". The sword shows as "Krev's Iron
Sword", and "Krev's Iron Sword (Fine)" after it is tempered to Fine.

## Text replacement

`<Global=Name>` shows the value of the global `Name`. The format follows the type of the
global, not its value: a float global prints two decimals, so 3 shows as "3.00", and a short or
long global prints none. A missing global shows `sInvalidTagString`, and so does a global that
the quest does not list.

The tag does not read the global itself when the quest lists it as a text global (`QUST QTGL`).
When the quest starts, it copies the value of each listed global. The tag shows the copy, so a
later change to the global does not change the journal text. Papyrus
`Quest.UpdateCurrentInstanceGlobal(global)` copies the value again. It answers true when the
quest already held a copy of that global. A listed global with no copy yet gets one, and the
call answers false. A global the quest does not list gets no copy and answers false. The call
also refreshes the quest's display names ([display names](#display-names)).

A quest that runs from the start of the game in OpenSky has no copies, because nothing started
it. Its tags show the current value of each listed global until the quest starts again.

Example: a bounty quest lists `BountyGold`, which is 100 when the quest starts. The objective
"Collect <Global=BountyGold> gold" shows 100. A script sets the global to 250; the text still
shows 100 until the script calls `UpdateCurrentInstanceGlobal`.

`<Global.Time=Name>` reads the value as hours. One hour or more prints with one decimal and
`sTimeHours`, such as "1.5 Hours". Less prints the minutes and `sTimeMinutes`, and a value of 0
or less prints "0 Minutes".

The other subtags read the value as `GameDaysPassed`, a day count from the vanilla start date:

| Subtag | Text |
| --- | --- |
| `Hour12` | the hour on a 12-hour clock |
| `Minutes` | the minutes past the hour |
| `Month`, `MonthWord` | the month's number or name |
| `Day`, `WeekDay`, `Year` | the day of the month, the weekday name, the year |
| `TimeSpan` | the span of the day the hour falls in |
| `Meridiem` | "AM" or "PM" |

The spans are `sTimeSpanMidnight` (23 to 1), `sTimeSpanNight` (1 to 5), `sTimeSpanSunrise` (5 to
8), `sTimeSpanMorning` (8 to 12), `sTimeSpanAfternoon` (12 to 17), `sTimeSpanSunset` (17 to 19),
and `sTimeSpanEvening` (19 to 23). A "Cap" suffix on any subtag capitalises the text.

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

When a quest starts, completes, or fails, the HUD shows its title over `sHUDStarted`,
`sHUDCompleted`, or `sHUDFailed` through the movie's `ShowNotification` call. Started plays
`UIQuestNew`, and completed plays `UIQuestComplete`. A new objective shows as one line with
`UIObjectiveNew`. A load shows nothing for the quests the save already had. Which change shows
which text is OpenSky's reading. `openskycli game state hud` lists the shown notices.

Other world changes use the same big notice, from `WorldNoticeText`:

| Change | Top line | Bottom line |
| --- | --- | --- |
| The player finds a map marker | Location name | `sDiscoveredText` |
| A script clears a location (`Location.SetCleared`) | Location name | `sCleared` |
| A spell tome teaches a spell | Spell name | `sSpellAdded` |
| `Game.TeachWord` teaches a new word | `sShoutAdded` | The word, in the shout layout |
| `ModActorValue` raises the player's `Dragon Souls` | `sDragonSoulAcquired` | `sSingleDragonSoulCount` or `sMultipleDragonSoulCount` |

`ObjectReference.AddToMap` on a hidden marker shows the line `sMapMarkerAdded`. Which change
shows which text is OpenSky's reading.

Journal text fills `<Alias=Name>` tags and the pronoun subtags of the Creation Kit wiki
[Text Replacement](https://ck.uesp.net/wiki/Text_Replacement): `Pronoun`, `PronounObj`,
`PronounPos`, `PronounPosObj`, `PronounRef`, and `PronounInt`, each from its `sPronoun` setting,
and `Gender`, from `sGenderMale` ("male") or `sGenderFemale` ("female").
A `Cap` suffix capitalises the word. `<Alias=Player>` works without a `Player` alias.

## Quest page layout

The movie lays out the quest page itself. The engine only sends the data.

- When the quest list arrives, the movie writes every list entry in capitals. The big title
  above the description takes that text and shrinks it to fit on one line. It does not wrap.
- The list shows the quests that are not complete first, in the order the engine sends them.
  A divider row follows, then the completed quests. A `$MISCELLANEOUS` entry comes last when
  at least one misc objective is open. Completed quests are grey (`0x606060`), the
  others white (`0xFFFFFF`). The active quest shows the equipped icon.
- The description starts at a fixed top and wraps inside the panel's fixed width. The
  objectives follow it, as the flowchart below shows.
- Each objective row shows the frame `Active`, `Completed`, `Failed`, or `Normal`, with a
  `Selected` variant for the highlighted row. A row without text shows `None`.
- With no quest, the movie writes "No Active Quests" into its own text field, empties the
  title and the description, and hides the header.

```mermaid
flowchart TD
    A[Quest chosen] --> B{"Miscellaneous?"}
    B -- no --> C[Set the description, wrap to the panel width]
    C --> D[Measure the bottom of its last line]
    D --> E["OBJECTIVES header: bottom + 25 px"]
    E --> F["List top: header + 10 px"]
    B -- yes --> G[Hide the header<br/>list top at the description top]
    F --> H["List height: max(40, 470 − list top)<br/>scroll bar 20 px shorter"]
    G --> H
```

For example, a description that ends at y = 300 puts the header at 325 and the list at about
335, so the list frame is 470 − 335 = 135 px high.

The bottom bar on the quest page shows `$Toggle Active` (Enter) and `$Show on Map` (M), and the
date line from the engine's player information. The bar's `InitBar` asks for that information
with `RequestPlayerInfo`, and `SetPlayerInfo(date, level, percent)` writes it: the date line, the
level number, and the progress to the next level from 0 to 100. OpenSky calls `SetPlayerInfo`
when the menu opens, with the date line and level the Tween menu shows. `SwitchPageToFront` sets
the bar's mode from the menu's `iCurrentTab`, not from its own argument, so the tab index is set
first. Both buttons hide for a completed quest, and
`$Show on Map` also hides when the engine says the quest cannot be shown on the map. The level
meter shows only on the Stats and System pages.

## Not done yet

- A quest the runtime does not track is not shown. The page shows runtime state, not the plugin.
- Vanilla quests move forward through dialogue. The page shows what the stage says, whatever
  set it.
- The Stats page counts only the stats in the table above.
