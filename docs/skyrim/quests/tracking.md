---
type: Game Behaviour
title: Quest tracking
description: Which quests the player tracks, when the game tracks a new quest by itself, and the one switch that shows or hides the targets of every misc quest.
tags: [engine, quests, journal, markers]
---

# Quest tracking

A tracked quest is "active" in the journal movie's words. Its targets show on the HUD compass and on
the [map](../ui/world-map.md#quest-targets). The [journal](../ui/journal.md) shows the tracking and
lets the player change it.

## A quest's own flag

Each quest has its own tracked flag. The journal's `ToggleQuestActiveStatus` call flips it, and
so does the script function `Quest.SetActive`. The flag is kept in the save.

`SetActive` makes no checks: it works on a stopped, a completed, a type 0, and a miscellaneous
quest. It shows no notice, plays no sound, and does not change the misc switch below. The change
alone does not make the quest part of the save. The flag is saved with the quest's other flags once
one of those has changed, which is always so for a quest that has started.

## The misc switch

There is one more switch, for all misc quests (type 6) together. It is not kept per quest or
per objective.

- The journal's "Miscellaneous" row is that switch. When the player toggles the row, the movie
  flips the row's `active` and calls `ToggleShowMiscObjectives(active)`. The game stores the
  value as it is. It plays the sound `UIQuestActive` when the switch turns on and
  `UIQuestInactive` when it turns off.
- The row does not change any misc quest's own flag. In the misc objective list, the toggle
  sends `ToggleQuestActiveStatus` for the objective's own quest.
- A new game starts with the switch on. The save keeps it, and a save without a value loads it
  as on.
- A misc target is drawn only when its own quest is tracked and the switch is on. So with the
  row off, every misc marker hides. With it on again, the markers of the misc quests that are
  tracked come back ([objective targets](../formats/quest-records.md#objective-targets)).

## Tracking a new quest

The game tracks a quest by itself only when nothing counts as tracked at that moment. It checks
when an objective becomes displayed. Something counts as tracked when one of the objectives the
journal lists (open, completed, or failed) meets one of these rules:

- Its quest is tracked and is not a misc quest, whatever the objective's state.
- Its quest is tracked and is a misc quest, the misc switch is on, and the objective is open.

When nothing counts as tracked, the game tracks the quest. When that quest is a misc quest, it
also turns the misc switch on.

```mermaid
flowchart TD
    A[An objective becomes displayed] --> B{"Non-misc quest that already showed an objective?"}
    B -- yes --> Z[Nothing changes]
    B -- no --> C{"Does anything count as tracked?"}
    C -- yes --> Z
    C -- no --> D[Track the quest]
    D --> E{"Misc quest?"}
    E -- yes --> F[Turn the misc switch on]
    E -- no --> G[Show the new quest notice and mark the quest as started]
```

A non-misc quest runs this check once, at its first shown objective. At that moment the game
also shows the new quest notice and marks the quest as started. A misc quest never gets that
mark or the notice, so the check runs again each time one of its objectives becomes displayed.

Example:

1. New game. The switch is on, and no quest is tracked.
2. A favour quest (misc) shows its first objective. Nothing counts as tracked, so the favour
   quest becomes tracked. Its marker shows.
3. The player turns the "Miscellaneous" row off. The favour quest stays tracked, but its marker
   hides.
4. A main quest shows its first objective. The only tracked quest is misc and the switch is off,
   so nothing counts as tracked. The main quest becomes tracked, and the switch stays off.
5. A second favour quest starts. The tracked main quest counts, so the second favour quest stays
   untracked.
6. The player turns the row on again. The first favour quest's marker comes back. The second
   does not, because it is not tracked.
