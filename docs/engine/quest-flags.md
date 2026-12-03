---
type: Engine
title: Quest flags
description: What each quest, stage, log entry, and alias flag of a QUST record does in the
  game, how a log entry starts its next quest, and which of them OpenSky acts on.
---

# Quest flags

A `QUST` record holds four sets of flags: on the quest (`DNAM`), on each stage (`INDX`), on each
log entry (`QSDT`), and on each alias (`FNAM`). The byte layout is in
[quest records](../formats/quest-records.md). This page says what the game does with each bit.
[Quest state](quest-state.md) describes the start and the alias fill that use them.

## Quest flags

`DNAM` starts with a uint16 of flags. The game keeps the whole word and uses it for its own
state too, so several bits mean one thing in the file and another while the game runs.

| Bit | In the file | While the game runs |
| --- | --- | --- |
| `0x0001` | Start game enabled | The quest runs. `Stop()` clears it |
| `0x0002` | | Completed. `CompleteQuest` or a complete log entry sets it |
| `0x0008` | Allow repeated stages | The same |
| `0x0010` | Replaced at load | A copy of the file's `0x0001`: "start game enabled in the data" |
| `0x0020` | | The quest-started notice was shown |
| `0x0040` | | Failed |
| `0x0080` | | Start-up or shut-down stages are running |
| `0x0100` | Run once | The same |
| `0x0800` | | Active: the player tracks the quest |
| `0x1000` | Replaced at load | Two or more condition-filled aliases share one condition list |
| `0x2000` | | Keep the instance data at the next stop |

xEdit names three more bits: `0x0004` "Add Idle topic to Hello", `0x0200` "Exclude from dialogue
export", and `0x0400` "Warn on alias fill failure". No code in the game program is known to read
them, nor `0x8000`. `0x4000` is read while the game runs, together with the kept instance data.

The game has no warning tied to `0x0400`. Its only alias fill warnings, "failed to fill aliases"
and "timed out filling aliases", are story manager log lines. They are written only while story
manager logging is on, whatever the quest's flags. The console command `SetQuestAliasLogging`
does nothing.

- A quest with a story manager event (`ENAM`) loses `0x0001` at load. So it never starts with
  the game, whatever its record says.
- The new-game pass starts the quests with `0x0010`. After a load, it starts those that the
  save does not know.
- Completing a quest shows the "completed" notice, unless its type is 6 (miscellaneous), and
  clears the active bit. Failing does the same, and a failed quest also counts as completed.
- The first time an objective is displayed, the quest-started notice shows, unless the quest
  is miscellaneous, and the quest becomes active.
- A reset marks every stage not done, sets the current stage to 0, resets the objectives, and
  clears completed, failed, and the started notice. So the notice can show again.
- `IsStarting` is true while the quest runs and `0x0080` is set, or its persistent references
  still load. `IsStopping` is true while the quest does not run and `0x0080` is set.
  `IsStopped` is true when neither `0x0001` nor `0x0080` is set.

## Stage flags

| Bit | Meaning |
| --- | --- |
| `0x01` | Done. The game sets it; the file value is not used |
| `0x02` | Start-up stage |
| `0x04` | Shut-down stage |
| `0x08` | Keep instance data from here on |

Every start-up stage runs when the quest starts, in stage order, and the current stage becomes
the highest of them ([starting a quest](quest-state.md#starting-a-quest)). The scenes flagged
"begin on quest start" start only after the start-up fragments have finished.

The shut-down stages run when a running quest is found stopped: after `Stop()`, or after a start
that failed or was stopped while it started. They do not run when the quest completes. When
their fragments have finished, the quest's scenes stop, its aliases empty, and their
reservations end.

The instance data is the text a quest keeps for one run: the copies of its text globals
([text replacement](journal.md#text-replacement)) and the objects its aliases stored for
`<Alias=...>` tags. The last stop deletes it. A stage with `0x08` keeps it for that stop, and
so does an objective of this run that is still in the player's objective list. Each start makes
a new run with new instance data.

## Log entry flags and the next quest

A log entry that runs does three things, in this order:

1. `QSDT` `0x01` completes the quest. `0x02` fails it, which also completes it.
2. Its `CNAM` text goes into the journal.
3. Its fragment is queued. It runs later, not inside the call that set the stage.

### Next quest

`NAM0` names a quest that the entry starts. The start is asked for in step 2, so it needs all of
these:

- The entry has `CNAM` text. An entry without text never starts its next quest.
- The text is new in the journal. An entry that is already there is skipped, unless the quest
  allows repeated stages.
- The entry completes the quest (`QSDT` `0x01`).
- The next quest does not run.

The start goes through the queue like a script's `Start()`, so "Run Once" still applies. It is
asked for before the entry's fragment is queued, and both happen later.

Example: the last stage of a quest has one entry with text, the complete flag, and a next
quest. Setting the stage completes the quest and writes the text. On a later frame the next
quest fills its aliases and runs its start-up stages.

## Alias flags

`FNAM` inside an alias is a uint32. A field of another size is cut to 16 bits. The old fields
`BNAM`, `ONAM`, and `QNAM` add `0x1`, `0x2`, and `0x4`.

| Bit | Name | What the game does |
| --- | --- | --- |
| `0x1` | Reserves | No alias of another quest takes the reference or location. It ends at the stop |
| `0x2` | Optional | A failed fill does not fail the start |
| `0x4` | Quest object | A reference is a quest object if any alias that holds it has the bit |
| `0x8` | Allow reuse in quest | Without it, a reference in another alias of the quest is not taken |
| `0x10` | Allow dead | |
| `0x20` | In loaded area | The search stays in the loaded area |
| `0x40` | Essential | Applies if any alias that holds the reference has the bit |
| `0x80` | Allow disabled | |
| `0x100` | Stores text | The alias's object is stored in the instance data |
| `0x200` | Allow reserved | A reference or location another quest's alias reserves can still fill |
| `0x400` | Protected | |
| `0x800` | Replaced at load | Another alias forces its fill into this one (`ALFI`) |
| `0x1000` | Allow destroyed | |
| `0x2000` | Closest | The match nearest the player, not a random one |
| `0x4000` | Uses stored text | The reference gets a name bound to this run, even without `ALDN` |
| `0x8000` | Initially disabled | A reference the alias creates is disabled at once |
| `0x10000` | Allow cleared | A cleared location can fill a location alias |
| `0x20000` | Clear name when removed | The alias's display name leaves the reference with it |

- **Stores text.** When the run is made, right after the start-up fill, the alias's object is
  stored: the base object of a reference, or the location. After that, only `ForceRefTo` and
  `ForceLocationTo` store a new object. An empty alias stores nothing, and `Clear` keeps the old
  object. An `<Alias=...>` tag reads this stored object, so the text does not depend on which
  cells are loaded ([alias text](journal.md#alias-text)).
- **The stored NPC.** For an actor from a leveled list, start from the actor base the game rolled
  for it. Go up the template chain while the NPC takes its base data from its template (template
  flag `0x80`). The stored NPC is the first one that owns its name. A chain that ends at a
  leveled list, or at nothing, stores nothing.
- **Forced by another alias.** The fill pass skips an alias with `0x800`, because the other
  alias fills it. A required one must still end up filled.
- **Display names.** When a reference enters an alias that has an `ALDN` or `0x4000`, the
  reference gets a display name: the `MESG`, the quest, and the quest's current run. This happens
  in every start-up fill and in `ForceRefTo`, not on `Clear`. A reference that already has a name
  keeps it when the name comes from another quest, is a custom name, or comes from this quest's
  current run, even from another alias. A name from an earlier run of this quest is bound to the
  current run. So the first name applied wins. During a start, the current run is the run being
  started. The text and where it shows are in [display names](journal.md#display-names).
- **Initially disabled.** It applies to a "create reference to object" alias only. The game
  does not enable the reference again by itself; a script does.
- **Allow reserved and allow cleared.** A location alias tests each candidate location in two
  steps. Without `0x200`, a location that another quest's alias reserves is rejected. Without
  `0x10000`, a location that is cleared now is rejected. Three fill types run both tests: find
  a matching location, the location of a reference alias, and from an event. A specific location
  runs only the reserved test, so a cleared one fills even without `0x10000`. An external alias
  runs neither. Every fill type skips a deleted location. Reference aliases never read `0x10000`.
- **Which match wins with allow cleared.** Find a matching location sorts the candidates that
  pass the conditions into a cleared list and a list that is not cleared. It picks at random from
  the list that is not cleared, and uses the cleared list only when that one is empty. Without
  `0x8`, a pick that another alias of the same quest holds is removed and the pick runs again,
  until no candidate is left.
- **The cleared state.** Each location keeps a stored cleared state. A test without `0x10000`
  first refreshes it, at most once per game hour (the hour is floor(game days passed x 24)).
  The refresh looks at the location's references of one location reference type, likely the boss
  type. A location with at least one such reference is cleared when every one of them is
  defeated. A location with none keeps its stored state. With `0x10000` the stored state is read
  without a refresh, so it can be up to one game hour old.

  Example: two dungeons match. A is cleared and B is not. Without the flag only B can fill. With
  the flag B still fills, because a match that is not cleared wins. When only A matches, the fill
  fails without the flag (an optional alias stays empty), and A fills with it.
- **Clear name when removed.** When the reference leaves the alias (`Clear`, a `ForceRefTo` that
  replaces it, or the quest stop), the name is removed only when the alias has `0x20000` and an
  `ALDN`, and the reference's name uses this alias's `MESG` and this quest. The run is not
  compared. For an item in a container, the inventory entry loses the alias tag and the matching
  name too. Without `0x20000` the name stays for good, and it blocks every other quest's name. A
  name set only by `0x4000` is never removed.

## Where OpenSky differs

- OpenSky keeps its own quest state and does not use the runtime bits of the quest flags word.
- A quest's own stop finishes at once, and setting a shut-down stage stops the quest
  ([starting a quest](quest-state.md#starting-a-quest)).
- An alias stores a reference's base object, not a location, because an `<Alias=...>` tag
  names only references. The stored NPC is the leveled actor's rolled base, without the walk up
  the template chain.
- A display name shows in the crosshair prompt, the dialogue speaker name, and every actor name
  (the health bar, combat and magic notices). The inventory lists, the item card, and
  enchanting do not show it, and a tempered item adds no quality word. The text is built at
  each read and cached only with the actor names. An `<Alias=...>` tag of an alias with `ALDN`
  shows the stored object's name, not the `MESG` text.
- OpenSky fills a location alias only from a specific location or an event. The cleared test
  reads the location's scripted cleared state as it is now, with no hourly refresh from its boss
  references.
