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

A tracked quest is "active" in the movie's words. Its targets show on the HUD compass and on
the [map](world-map.md#quest-targets), and its open objectives use the `Active` frame.
A journal quest is tracked when it first shows an objective, as a new quest is in the game. The
player can untrack it, and it then stays untracked. Tracking is saved in the `QTRK` chunk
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
  `bHasMiscQuests`. The fifth, `bAllowShowOnMap`, enables the "Show on map" button.
- `onQuestHighlight` sends `RequestObjectivesData` with no arguments when the highlighted row
  has no `objectives`, and reads them straight after the call. The engine finds the row through
  the title list's selection. FormID 0 is the misc row.

The page makes two more calls to the engine:

- `ToggleQuestActiveStatus(formID, instance)` asks to flip tracking of the selected quest. The
  answer is the new state, which the movie writes into the row's `active`.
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

The app names an alias through the loaded cells: the alias's reference, then that reference's
name. So a fill outside the loaded area shows the invalid-tag text.

## Text replacement

`<Global=Name>` shows the current value of the global `Name`. A whole value prints as an
integer, and a fraction to two places, as the wiki gives for a float global. A missing global
shows `sInvalidTagString`. The game keeps the value from when the quest started, unless a script
calls `UpdateCurrentInstanceGlobal`; OpenSky shows the current value.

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

## Stats page

The Stats page is `/QuestJournalFader/Menu_mc/StatsFader/Page_mc`. On load it builds six
categories: General, Quest, Combat, Magic, Crafting, and Crime. When the page first opens and
its `bUpdated` is false, it calls `updateStats` with the callback `PopulateStatsList`. That
function reads its arguments in fours: the stat name without its `$`, the value, the category
index, and one value it does not read. It appends, so OpenSky calls it once per open, right
after the movie starts, and sets `bUpdated` so the page does not ask again.

The stats are the misc stats `Game.QueryStat` reads. The names come from the Creation Kit page
<https://ck.uesp.net/wiki/QueryStat_-_Game>, which lists 104 of them. The page does not give
categories. The list runs in the six groups' order, so OpenSky splits it there: General ends at
"Mauls", Quest at "Questlines Completed", Combat at "Bunnies Slaughtered", Magic at "Souls
Trapped", Crafting at "Wings Plucked", and Crime holds the rest. The page leaves out the
ten per-hold bounties, which is OpenSky's reading.

The stats are saved in the `MSTS` chunk. OpenSky counts these:

| Stat | Counted when |
| --- | --- |
| Quests Completed, and the quest type's own stat | A journal quest is completed the first time |
| Misc Objectives Completed | An objective of a misc quest is completed the first time |
| Locations Discovered | A map marker is discovered |
| Dungeons Cleared | A location clears |
| Skill Increases | A skill gains a level |
| Training Sessions | A trainer trains the player |
| Diseases Contracted | The player catches a disease |
| People, Animals, Creatures, Undead, Daedra, and Automatons Killed | The player kills an actor of that type |
| Weapons Made, Armor Made, Weapons Improved, Armor Improved | The player crafts or tempers one |
| Potions Mixed, Poisons Mixed | The player brews one, or cooks food |
| Food Eaten, Potions Used, Ingredients Eaten, Poisons Used | The player eats, drinks, or uses one |
| Gold Found, Most Gold Carried | The player picks up gold, or carries more than before |
| Barters, Chests Looted | The player trades, or opens a container |
| Hours Slept, Hours Waiting | The player rests |
| Words Of Power Learned, Words Of Power Unlocked, Times Shouted | The player learns, unlocks, or shouts |
| Souls Trapped, Soul Gems Used, Magic Items Made | The player traps a soul, recharges, or enchants |
| Ingredients Harvested, Nirnroots Found | The player harvests a plant |
| Books Read, Skill Books Read, Spells Learned | The player reads a book the first time |
| Locks Picked | The player picks a lock |
| Pockets Picked, Items Pickpocketed | The player pickpockets |
| Total Lifetime Bounty, Largest Bounty, Fines Paid | A bounty is placed or paid |
| Times Jailed, Days Jailed, Jail Escapes | The player is jailed, serves, or escapes |
| Items Stolen, Horses Stolen, Assaults, Murders, Trespasses | The player commits the crime |
| Days Passed, Days as a Vampire, Days as a Werewolf | The clock passes midnight |
| Mauls, Bunnies Slaughtered | The player kills in beast form, or kills a rabbit |
| Critical Strikes, Sneak Attacks, Backstabs | The player lands a critical hit or a sneak attack |
| Weapons Disarmed, Dragon Souls Collected | The player disarms an actor, or gains a dragon soul |
| Shouts Learned, Shouts Unlocked, Shouts Mastered | A script teaches or unlocks a word, or a soul unlocks a shout's last word |

`Game.IncrementStat` and `Game.QueryStat` change and read any of them. The quest type's stat is
the one its name gives: main quests count "Main Quests Completed", Dawnguard quests (type 10)
"Dawnguard Quests Completed", and so on. Every other stat stays 0 until a script counts it, as
Persuasions, Bribes, and Intimidations do in the game too.

The four "Favorite" rows show a name instead of a count: the weapon, the spell, the school, and
the shout the player used most, or "None"
([general stats](statistics.md#favourites)).

What raises each stat in the game is on [General stats](statistics.md).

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
  the engine reports miscellaneous objectives. Completed quests are grey (`0x606060`), the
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
