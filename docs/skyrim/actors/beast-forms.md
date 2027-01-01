---
type: Game Behaviour
title: Beast forms
description: "How the game changes the player into a werewolf or a vampire lord: the scripts, the race and graph, the cape, the crime, the perk tree."
tags: [engine, player, scripting, crime]
---

# Beast forms

The player can take two beast forms: the werewolf, through the Beast Form power, and, with
Dawnguard, the vampire lord. A beast form swaps the player's race, body, and behaviour graph,
and takes away most of the player's actions.

Sources: UESP "Skyrim:Lycanthropy", "Skyrim:Vampire Lord", and "Skyrim:Crime"; the Creation
Kit pages "SetBeastForm - Game", "SendWereWolfTransformation - Game", and "Crime".

## The scripts do the change

The game runs a beast form in Papyrus. The power's effect script starts a quest, and the quest
script does the change. Its natives were read from the string table of the install's
`playerwerewolfchangescript.pex` and `dlc1playervampirechangescript.pex`:

| Step | Natives |
| --- | --- |
| Lock the player in | `DisablePlayerControls`, `ForceThirdPerson`, `SetBeastForm(true)`, `EnableFastTravel(false)` |
| Change the body | `UnequipAll`, `SetRace` to `WerewolfBeastRace` or `DLC1VampireBeastRace`, `EquipItem` |
| Give the form's powers | `AddSpell`, `AddShout`, `EquipShout`, `AddPerk` |
| Report the crime | `SendWereWolfTransformation` |
| Feed, and count perk progress | the feed perk's fragment calls the script's `Feed`; `IncrementStat`, `SetValue` |
| Change back | `PlayIdle` with the change-back idle, then `SetRace` with the original race, `SetBeastForm(false)` |

The form is told by two facts. `SetBeastForm(true)` sets a flag on the player. The race
says which form it is: `WerewolfBeastRace` is the werewolf and `DLC1VampireBeastRace` the
vampire lord. These are the races the two change scripts set. A flag with another race is a
form a mod adds.

The race has its own behaviour project. `WerewolfBeastRace` names
`Actors\WerewolfBeast\WerewolfBeastProject.hkx`, and `DLC1VampireBeastRace` names
`Actors\VampireLord\VampireLord.hkx`. The character races name projects under `Actors\Character`:
`DefaultMale.hkx`, and `DefaultFemale.hkx` for the female graph. When the player's race and sex name
a project other than `DefaultMale.hkx`, the player runs that project's graph and rig in place of the
male character set, and the body waits for it. A female player so runs the female character file,
whose properties differ, such as `IsFemale` 1, and keeps the first-person graph.

A beast form has no first-person graph.

The body comes from the race, as an NPC's does: the race's skin (`WNAM`) and skeleton
(`ANAM`). Neither beast race has the FaceGen Head flag, so no head parts are added.
In a beast form, these keys do nothing: inventory, magic, map, skills, the camera switch, and
the favourites hotkeys. The journal, the wait key, and the shout key still work. The shout key
uses the howl or the vampire power the script equipped.

Two activation rules:

- A race without the `RACE` `DATA` flag "Can Pick Up Items" (bit 28) cannot take an item.
  Both beast races lack it; `NordRace` has it.
- A beast form cannot start a conversation.

Containers, doors, locks, and the "Feed" choice on a corpse come from the data. The change
effects add perks with Filter Activation entries, such as `PlayerWerewolfFeed` and
`DLC1VampireActivationBlocker`, and the [perk activation](../progression/perks.md) rules apply them.

### The Vampire Lord's cape and skin

The cape is the armour `DLC1VampireLordCape` (`02015BC1` in `Dawnguard.esm`): not playable,
biped slot 35, with the addon `DLC1VampireLordCapeAA` and the model
`Actors\VampireLord\Character Assets\VampireCape.nif`. Harkon gets it from his outfit
`DLC1dunHarkonVampireLordRoyalOutfit`, and the NPC turn quest equips it by script.

The player's Vampire Lord has no cape. The player's change script equips
`DLC1ClothesVampireLordArmor`, which has no cape part, and the game never equips the cape on
its own. The default object "Verlet Cape" names the cape only to start its cloth
([cape cloth](cape-cloth.md)), not to dress anyone. A cape equipped by hand on the player
swings too.

The cape is not Havok cloth. Its model is one unskinned shape, `VampLordCapeMesh`, with 70
vertices and 108 triangles, parented to `NPC Spine2 [Spn2]`. The game runs its own
point-and-stick simulation (Verlet) on it: 12 vertices are pinned to the spine bone, gravity
is −1500 units/s², the solver runs 50 rounds per step with a fixed time step, and a capsule
50 units up stops the cape passing into the body. Walking and stopping need no extra data:
the hem swings because the pinned edge moves. Two short sequences in the model show the cape
(alpha test at 110) and hide it (alpha test at 255).

```mermaid
flowchart TD
    A[Change to the Vampire Lord] --> B{"Who changes?"}
    B -- player --> C[Script sets the race and equips the armour]
    C --> D[No cape]
    B -- Harkon --> E[Outfit holds the cape]
    B -- other NPC --> F[Turn quest script equips the cape]
    E --> G
    F --> G
    G --> H["12 pinned vertices follow the spine<br/>the rest fall under gravity −1500"]
    H --> I[The hem swings while walking and settles after a stop]
```

The body has no tint layers. Its colour is the shader of `VampireLord.nif`: an environment map
shader with `VampireLord.dds`, its normal map, a subsurface map, the cube map `ShinyDullDS_e`,
and a mask. Glossiness is 14, the specular colour (0.725, 0.725, 0.788) at strength 2.9, and
the environment map scale 2.05. The emissive colour is black. In the game the skin looks pale
grey-green.

## The crime

`Game.SendWereWolfTransformation` reports the change as a crime when an actor detects the
player, while the script's beast form flag is on. The game goes through the loaded actors near the
player and stops at the first one that can report. That actor is alive, has its AI on, detects the
player, and does not ignore the crime. An actor ignores it when one of its factions has the "ignore
werewolf" flag, or when it is a unique NPC with the relationship Friend or better.

The crime goes to that witness's crime faction. A witness without one passes the crime to the owner
of its own placed reference, and with no owner either, nobody charges it
([Crime](../crime/bounty.md) has the steps). The place's crime faction is never asked. The price is
that faction's `CRVA` werewolf price, 1000 in every vanilla hold, added once. No other faction gets
a report from the same call. Other actors nearby can become witnesses who know the crime, and they
add no gold. The game keeps no memory of an earlier report, so a second call can charge again.
Example: a guard of Whiterun and a guard of Riften both see the change. Only the hold of the guard
who comes first in the list charges 1000.

[Crime](../crime/bounty.md) has the details.

## IsBeastRace is not a beast form

The character graph variable `IsBeastRace` follows the `IsBeastRace` keyword. On the install,
only `ArgonianRace`, `KhajiitRace`, and their vampire races carry it. It selects the claw
attacks of those races. The werewolf and vampire lord races do not carry it, so it is false in a
beast form. `GetIsRace` and `GetPCIsRace` read the race of the base record, which `SetRace` changes
too, so they answer the beast race during a form. The same holds for an NPC that a script turned
into a werewolf.

## The perk tree

In a beast form, the skills key opens the form's own perk tree (UESP
[Lycanthropy](https://en.uesp.net/wiki/Skyrim:Lycanthropy) and
[Vampire Lord](https://en.uesp.net/wiki/Skyrim:Vampire_Lord)). `Dawnguard.esm` puts the trees on
two `AVIF` records that `Skyrim.esm` leaves without a tree: the Werewolf tree on
`AVHealRatePowerMod` and the Vampire Lord tree on `AVMagickaRateMod`. The menu names them by the
`Werewolf Perks` and `Vampire Perks` actor values. Without `Dawnguard.esm` there is no tree, and the
skills key does nothing in a beast form.

The tree opens alone, with no skill list around it. Its points are not the level's perk points. They
are the change script's globals in `Dawnguard.esm`:

| Tree | Points to spend | Progress | Needed for the next point |
| --- | --- | --- | --- |
| Werewolf | `DLC1WerewolfPerkPoints` | `DLC1WerewolfFeedPoints` | `DLC1WerewolfNextPerk` |
| Vampire Lord | `DLC1VampirePerkPoints` | `DLC1VampireBloodPoints` | `DLC1VampireNextPerk` |

The tree opens alone, with no skill list around it. Buying a perk takes one point from the global
and runs the same refusal checks a skill perk has ([skills menu](../ui/skills-menu.md)). A beast
tree has no legendary step.
