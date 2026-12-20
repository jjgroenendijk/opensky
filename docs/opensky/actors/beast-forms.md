---
type: Subsystem
title: Beast forms
description: "How OpenSky runs a beast form: the natives it implements, the behaviour project swap, the perk tree menu, and the debug switch."
tags: [engine, player, scripting, crime]
---

# Beast forms

The game's rules are on [the Skyrim page](../../skyrim/actors/beast-forms.md).

## What OpenSky adds

OpenSky does not run a timer or count feedings. It gives the natives their effects, and the
rules on the Skyrim page.

When the player's race and sex name a project other than `DefaultMale.hkx`, the player runs that
project's graph and rig in place of the male character set, and the body waits for it. A female
player so runs the female character file, whose properties differ, such as `IsFemale` 1, and keeps
the first-person graph. The scripts and the debug switch force the third-person camera. When the
race changes back, the character graphs return. They stay loaded during the form.

The player's change script equips `DLC1ClothesVampireLordArmor`, which has no cape part, and OpenSky
never equips the cape on its own. The engine default object "Verlet Cape" names the cape only to
start its cloth ([cape cloth](cape-cloth.md)), not to dress anyone.

Back, or moving down from a perk with nothing below it, closes the menu. `openskycli game state`
reads the open page as "... beast tree (N points)".

## Checking it in the game

`openskycli game debug form werewolf`, `vampirelord`, or `none` sets the race and the
`SetBeastForm` flag without the change scripts. Like the scripts, it first takes off everything
the player wears, because worn clothes cover the beast skin and have no model for a beast race.
It does not put on the form's own clothes. `state player` shows `form` and the
`behaviorProject` the body runs.

OpenSky counts "first witnessed change" per crime faction ([crime](../crime/bounty.md)); UESP does
not say whether it is per hold or for the whole game.
