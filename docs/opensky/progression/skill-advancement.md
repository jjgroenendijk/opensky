---
type: Subsystem
title: Skill advancement
description: How OpenSky reports a skill use, where it stores the experience, and where it reads the rules in its own way.
tags: [engine, progression, skills, leveling, combat, magic, actor-values]
---

# Skill advancement

The game's rules are on [the Skyrim page](../../skyrim/progression/skill-advancement.md).

## The path

1. A system that performs an action reports it.
2. The skill's own numbers turn it into experience.
3. The experience builds up on the skill.
4. Crossing the threshold raises the skill by one point, and banks that point's worth toward the
   character level.

OpenSky
follows the worked example, because it has numbers, and a test checks that number.

## Where experience is stored

In the eighteen "Skill Advance" actor values, indices 114 to 131. They are in the same order as the
skills at 6 to 23.

A separate world state component was the other option, and was rejected:

1. The vanilla table already has these slots for exactly this number. A second store could disagree
   with them.
2. `GetActorValue OneHandedSkillAdvance` is a question scripts and the console can ask. This way the
   answer is the same number the runtime spends.
3. Actor values are already logged and saved, so skill progress survives a load with no new save
   chunk.

The cost: a script can write skill progress with `SetActorValue`, as vanilla also allows. The write
is stored as a distance from the record value, like a trained point
([actor values](actor-values.md)).

The cost of the next point uses the base skill, never the modified one. A Fortify One-Handed potion
raises damage, not the number of blows the next point needs.

## Reporting a use

One reporting call, with an empty default, is shared by melee, the combat loop, projectiles, and
casting. The game view implements it once. So a swing, a blow taken, an arrow, and a spell reach the
same thresholds by one path, and a test scene with no progression reports nothing.

A use event has who acted, the kind of action, and its base experience. It does not name a skill.
A weapon's skill depends on its animation type, and armor's skill on what the target wears. Only
the session knows those.

Only the player advances: "for the player only" (<https://ck.uesp.net/wiki/AdvanceSkill_-_Game>).
NPC skills come from their records. Every dropped use is counted: an NPC's use, an action no skill
claims, an empty amount, and a skill with no `AVSK` in the load order.

## Reading the Block settings

OpenSky keeps the engine values for the Block settings and reads each pair as `base + mult *
damage`; with the partners at 0 the damage term does not matter. A bash teaches Block and not the
weapon's skill. This is our reading: UESP names Block as the skill a bash trains and says nothing of
the weapon skill.

## Armor: the slot roll

OpenSky follows the community description on the Skyrim page.

## Crossing the threshold

Each point raises the base skill by one, stored as a distance from the record value. So a trained
skill survives a level change, a race change, or a new load order.

A skill that gains a level shows a HUD notice from the `sSkillIncreased` setting, "%s Increased to
%i", with the skill name and its new level. While an earned character level waits for the skills
menu, the HUD shows `sLevelUpAvailable`, and again after every 5 minutes of play. Time in a paused
game does not count.

## Experience multipliers

A melee hit reports a power attack as the power-attack action and a bash as the bash action. A
power bash reports the bash action, because the action list has no power-bash value. A melee hit
names its weapon as the object; a bash names none.

An effect whose archetype OpenSky does not implement still becomes active when it carries a
perk, because the perk is the whole point of the effect.

Without character leveling (as in tests of skills alone), the experience is still computed and
reported, but not banked.

## Papyrus

Both act on the player only. Both refuse a name that is not one of the eighteen skills, and refuse
when the session has no progression. Names use the record names too, so the wiki's
`Game.AdvanceSkill("Marksman", 50.0)` raises Archery ([actor values](actor-values.md) lists
the names).

Crafting, Sneak, and Destruction's difficulty change report their skill use too.
