---
type: Game Behaviour
title: Soul trap
description: Which soul a dying actor has, which gem it fills, how a filled gem is stored, and Actor.TrapSoul.
tags: [engine, magic, soul-gems, enchanting]
---

# Soul trap

The Soul Trap archetype is a held effect with no actor value. The Creation Kit: "If the target
dies while this effect is active, fills a soul gem carried by the caster. If the caster dies,
the effect is dispelled without filling any soul gem"
(<https://ck.uesp.net/wiki/Magic_Effect>).

## The soul

UESP "Skyrim:Souls" (<https://en.uesp.net/wiki/Skyrim:Souls>):

> All NPCs, Dremora, and ghosts have Black souls, which are as powerful as Grand souls but only
> fit in Black soul gems or The Black Star.

Any other creature's soul follows its level. The thresholds are game settings, the same numbers
as the UESP table:

| Soul | Charge | Level from | Setting |
| --- | --- | --- | --- |
| Petty | 250 | 1 | |
| Lesser | 500 | 4 | `iLesserSoulActorLevel` |
| Common | 1000 | 16 | `iCommonSoulActorLevel` |
| Greater | 2000 | 28 | `iGreaterSoulActorLevel` |
| Grand | 3000 | 38 | `iGrandSoulActorLevel` |

The Creation Kit says `GetIsCreature` always returns 0 and that the `ActorTypeNPC` keyword tells
an NPC apart (<https://ck.uesp.net/wiki/GetIsCreature>). On the install `NordRace` and `DremoraRace`
carry it and `WolfRace` does not, which matches UESP for those three. Ghosts were not checked.

## The gem

UESP "Skyrim:Soul Trap (effect)" (<https://en.uesp.net/wiki/Skyrim:Soul_Trap_(effect)>): "Souls
will always fill the smallest empty Soul Gem that can accommodate it." A black gem holds any soul,
and a black soul fits only in a black gem.

A filled gem is stored in one of two ways:

- The `SLGM` `NAM0` field names a filled record. UESP: "This is only used twice, once for an empty
  Grand and an empty Black Soul Gem" (<https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/SLGM>).
  When the soul fills such a gem to its capacity, the empty gem is swapped for the filled record,
  so it stacks with the game's own filled gems.
- Any other gem keeps the soul on its own copy. UESP notes that the
  game's self-filled gems "do not stack properly".

The HUD shows `sSoulCaptured`, or `sSoulGemTooSmall` when no carried gem holds the soul.

## Who fills a gem

Any actor can fill a gem. The gem must be in the inventory of the caster of the effect. The effect
ends when its target or its caster dies. At that moment the target must be dead and the caster
alive. If the caster is dead, nothing is filled. A soul can be taken only once: a second trap on
the same body does nothing and shows no message.

The game picks the gem like this:

1. Only a gem whose record has no soul, and a copy with no soul in it.
2. Its capacity must be at least the size of the soul.
3. A black soul needs a gem that is marked to hold a person's soul.
4. The smallest capacity wins.
5. For a normal soul, when two gems have the same capacity, one that cannot hold a person's soul is
   preferred. Else the first one found stays.

Example: a caster with an empty petty, grand, and black gem traps a common soul. The petty gem is
too small. The grand and black gems have the same capacity, so the grand gem is filled.

When the soul is exactly the gem's capacity and the gem names a filled record, one empty gem is
removed and one filled gem is added. Else one gem of the stack keeps the soul on its own copy.

When the caster is the player, the HUD shows `sSoulCaptured` with a sound, or `sSoulGemTooSmall`.
The second also shows when the player has no gem at all. When an NPC fills a gem or fails, nothing
shows, and the player's soul count does not change.

## Papyrus

`bool TrapSoul(Actor akTarget)` runs the same fill for the calling actor
(<https://ck.uesp.net/wiki/TrapSoul_-_Actor>). It answers true only when a gem was filled.
