---
type: Game Behaviour
title: Havok behavior graphs in the vanilla player files
description: The census of the vanilla behavior graph files - the 55 classes, the variables and
  events, the first-person set that parallels the third-person one, and the packfile version.
tags: [havok, hkx, behavior, animation, census]
---

# Havok behavior graphs in the vanilla player files

## The census

The numbers come from a census of every `.hkx` under `meshes\actors\character\`. The layouts are
on the [HKX behavior graph objects](../formats/hkx-behavior.md) page.

There were 2,654 files with no container parse failure, every one a 64-bit `hk_2010.2.0-r1`
packfile: 2,609 animation, 35 behavior, 4 skeleton, 3 character, and 3 project files.

### The class set is a list

55 object classes appear across the 35 behavior files. The most
common, as `class objects files`:

```text
hkbStateMachineStateInfo 5269 35
hkbClipGenerator 4975 35
hkbClipTriggerArray 3707 35
hkbVariableBindingSet 3514 35
hkbBlenderGeneratorChild 3358 32
hkbStateMachine 1963 35
hkbStateMachineTransitionInfoArray 1895 31
hkbStateMachineEventPropertyArray 1560 35
hkbBlenderGenerator 1014 32
hkbModifierGenerator 773 28
hkbBoneWeightArray 742 28
hkbManualSelectorGenerator 473 29
BSSynchronizedClipGenerator 435 8
hkbBlendingTransitionEffect 397 30
BSIsActiveModifier 169 28
```

Three things follow:

- Five groups make up most of every graph: state machines with their state info and transitions,
  clip generators with their triggers, blender generators with their children, and the variable
  bindings that wire them to variables. Those, plus the transition effect and the modifier
  generator, cover most of the vanilla player graph.
- Every one of the 35 graphs is rooted at an `hkbStateMachine`, so evaluation has one entry shape.
- 12 of the 55 classes are Bethesda's own `BS*` extensions, such as `BSSynchronizedClipGenerator`,
  `BSIsActiveModifier`, `BSiStateTaggingGenerator`, `BSBoneSwitchGenerator`, and
  `BSCyclicBlendTransitionGenerator`. They sit in the middle of the vanilla graph.

### Variables and events are the runtime contract

There are 301 distinct variable names and 1,985 distinct event names. The game binds its state to
these, and they are names, not numbers, which keeps the binding readable: `bAnimationDriven`,
`iSyncSprintState`, `SpeedSampled`, `Direction`, `IsFirstPerson`. `mt_behavior.hkx` alone declares
67 variables and 931 events. The declared types check the decode for free, through Bethesda's naming:
`b*` variables decode as bool, `i*` as int32, and the blend and speed variables as real, in every
file.

### The two behavior sets are peers

`defaultmale.hkx` and `defaultfemale.hkx` each name one character file, which names
`Behaviors\0_Master.hkx`. `_1stperson\firstperson.hkx` does the same for
`_1stperson\characters\firstperson.hkx`, which names its own `Behaviors\0_Master.hkx`. There are 18
third-person behavior files and 17 first-person ones.
The third-person character file lists 1,656 clips and the first-person one 869. Clips are found
through the character file's list.

### No tagfiles

There is no tagfile among the vanilla behavior files: every file is a packfile of the version
described on the [HKX container](../formats/hkx-container.md) page.

## The first-person set

The install ships a complete parallel set under `_1stperson\`: its own project file, character file,
and 17 behavior files. The census shows it is a peer of the third-person set, not a subset
([first person](../camera/first-person.md)).
