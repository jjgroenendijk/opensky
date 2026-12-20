---
type: Game Behaviour
title: Papyrus quest scripts
description: Where the game's quest scripts exist, how stage fragments belong to log entries, and when
  a stage runs its fragments again.
tags: [engine, papyrus, quests, aliases]
---

# Papyrus quest scripts

## Instances

A quest's scripts exist whether the quest runs or not, so any script can read a stopped quest's
properties. Source: the Creation Kit wiki page "OnInit", which says a quest script initializes when
the game first loads.

## Stage fragments

The Creation Kit compiles each stage fragment into a numbered function on the generated script. The
`VMAD` tail's fragment table is the only record of which stage each function belongs to
([VMAD](../formats/vmad.md)).

Each fragment belongs to one log entry (item) of its stage. "The script fragments will be run for
all entries where the conditions pass" ([Quest Stages
Tab](https://ck.uesp.net/wiki/Quest_Stages_Tab)), with the player as Subject. For example, `MQ101`
stage 0 has five entries keyed on one global's value; value 0 is the normal start, and the others
are debug starts, so one passes.

All scripts on one quest are one object in the game.

- `SetStage` is latent: it returns once the fragments the call queued have run
  ([SetCurrentStageID - Quest](https://ck.uesp.net/wiki/SetCurrentStageID_-_Quest)).
- A fragment runs on the change into a stage. Setting a stage already reached runs nothing,
  unless the quest has the "Allow Repeated Stages" flag (`DNAM` `0x08`): then each `SetStage`
  runs the stage's items again ([Quest Data Tab](https://ck.uesp.net/wiki/Quest_Data_Tab)).
- A shut-down stage stops the quest. Its instances retire once the fragments that stage queued
  have run, unless the quest started again before that.
