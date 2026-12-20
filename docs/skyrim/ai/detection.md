---
type: Game Behaviour
title: Perception and detection
description: How an observer sees and hears a target in the game - the detection value, the sneak and noise terms, light level, stealth points, and how a combat group keeps a target.
tags: [game, ai, perception, detection, stealth, sneak]
---

# Perception and detection

This page covers what one observer makes of one target: how the detection value is computed,
and how a combat group keeps a target. What an alerted actor then does is on the
[combat](../combat/loop.md) page.

Sources:

- UESP, "Skyrim:Sneak", section "Remaining Undetected"
  (<https://en.uesp.net/wiki/Skyrim:Sneak>): the detection value, the attenuation, and the sound
  factor with its settings.
- UESP, "Skyrim:Skills" (<https://en.uesp.net/wiki/Skyrim:Skills>): the starting skill level.
- CK wiki, "Category:Detection" (<https://ck.uesp.net/wiki/Category:Detection>): the visual factor,
  the modified noticer skill, and detection events.
- CK wiki, "GetLightLevel" (<https://ck.uesp.net/wiki/GetLightLevel>) and "Perk Entry Point",
  Mod Detection Light (<https://ck.uesp.net/wiki/Perk_Entry_Point>): the light level scale.
- xEdit `Core/wbDefinitionsTES5.pas`: the condition function indices.
- Creation Kit wiki: what `GetDistance`, `GetLineOfSight`, and `GetDetected` return.

## The formula

The game computes one value for an observer and a target. The formula is the same for every
target:

```text
Detection Value = fSneakBaseValue + Sound + Visual + Skill

attenuation = ((range - distance) / range) ^ 2, never below 0
range       = fSneakMaxDistance, times fSneakExteriorDistanceMult for an observer outdoors,
              times fSneakFlyingDistanceMult when the observer or the target flies

Skill  = fSneakSkillMult * (attenuation * Weight * Noticer - Sneaking * Sneaker)
Sound  = fSneakSoundsMult * (Action + Movement) * attenuation
         * (1 with line of sight, fSneakSoundLosMult without)
         * (1 + Sleeping * fSneakSleepBonus)
Visual = InViewCone * attenuation * Moving * Light * Blindness * Size
```

Sound and Visual are never below 0.

Skill:

- Noticer is the observer's Sneak skill, mapped onto `fSneakPerceptionSkillMin` to
  `fSneakPerceptionSkillMax`: `min + (max - min) * skill / 100`. This is a line, not a clamp.
  The install sets 0 and 100, so Noticer is the skill itself.
- Weight is `1 + InCombat * fSneakAlertMod + Sleeping * fSneakSleepMod + FightingAnother *
  fSneakCombatMod`. InCombat is an observer in combat. FightingAnother is an observer whose
  combat target is another actor. On the install the first two settings are 0 and
  `fSneakCombatMod` is -0.4, so only a busy fighter notices less.
- An observer whose running package has type 9 (Ambush) in `PKDT` adds 2.5 to Weight for its
  [ambush target](#ambush-packages). Any other target adds `fSneakAmbushNonTargetMod`: -0.25
  by default, but `Skyrim.esm` sets it to 0.
- Sneaking is 1 for a target in sneak mode, and 0 for any other target. So **a target that
  does not sneak loses nothing for its Sneak skill**. A standing player in plain view is seen
  even in a dark room.
- Sneaker is the target's Sneak skill. For the player it is first `fPlayerDetectionSneakBase +
  fPlayerDetectionSneakMult * skill` (10 and 0.4). Then the perk entry point Modify Detection
  Sneak Skill runs. The same player rule applies to Noticer when the observer is the player.
- Only the observer's part is attenuated.

Sound:

- Movement is `(12 + 0.5 * equipped weight) * Movement Noise Mult`, times `fSneakRunningMult`
  when running, and 0 when the target does not move.
- Action is the sound level of the attack or cast the target makes now, times the whole part
  of `fSneakActionMult`.
- An ambush target is heard as if in line of sight: `fSneakSoundLosMult` is skipped.

Visual:

- InViewCone is tested only with a line of sight. It is 0 when the target's Invisibility is
  above 0, so an invisible target can only be heard.
- Moving is `1 + running * fSneakLightRunMult + moving * fSneakLightMoveMult`. Then the perk
  entry point Mod Detection Movement runs.
- Light is `light level * multiplier + fDetectionSneakLightMod`. The multiplier is
  `fSneakLightMult` indoors and `fSneakLightExteriorMult` outdoors. So a fully dark interior
  still gives 15.
- Blindness is `(100 - observer Blindness) / 100`, and 0 for a sleeping observer.
- Size is 0.5, 1, 1.5, or 2 for a small, normal, large, or very large target.
- Crouching does not change Visual. It works only through the Sneaker term.

Rounding: a total between 0 and 1 becomes 1. Any other total loses its fraction. A result of
exactly 0 becomes -1. So sight never gives 0; the value 0 means "noticed an event" (below).

### Ambush packages

The ambush term needs the observer's running package to have type 9 in `PKDT`. Nothing else
turns it on: no procedure, flag, furniture, or location. The observer also gets no test that it
stands inside the package's location.

The target is the ambush target when it matches the package's target data, the same target data
other packages use:

1. The target must be in the same interior cell, or the same worldspace, as the package target.
2. A target spec that names a reference, an object, or an object type decides the match.
3. Otherwise the target matches when it is inside the target's radius around the target position.
4. A package with no target data makes every target the ambush target.

Nothing else changes for the ambush target. The range, the view cone, the light, and the visual
term stay as for any target, and the visual term still needs a real line of sight.

Every package in the three masters and the DLC has type 18 or 19, and the game builds no type 9
package at run time. Vanilla ambushes, such as a draugr in a coffin, use Sleep, Sit, Sandbox, or
Patrol packages, so they never get the term. Only a plugin's type 9 package reaches it.

Worked example: an observer with Sneak 50 runs a type 9 package whose target is the player.
The player, not sneaking, stands at half the range, so the attenuation is 0.5^2 = 0.25. Weight
is 1 + 2.5 = 3.5, so the observer's part of the skill term is 0.25 *3.5* 50 = 43.75 instead
of 12.5, before `fSneakSkillMult`.

### Range and view cone

- Inside the range the formula always runs. Beyond it, it does not run at all.
- The range is multiplied by 0.75 for an observer in combat when the target is not the player
  and not its combat target.
- More than 60 degrees off the observer's facing, the range for a line of sight shrinks in a
  straight line, down to 0.75 times (indoors) or 0.5 times (outdoors) directly behind.

- No rule detects a target only because it is in line of sight.

### Detection events

When the sight value is not positive, or the target is out of range, the observer checks the
target's last sound event and its projectiles. [Detection events](detection-events.md)
gives the distances, what makes an event, and the sound levels.

### Light level

- The level starts as a light value stored for the actor, as a whole number. Asking for a
  detection marks the target, so its light is sampled.
- An observer with a Night Eye value above 0 multiplies it by 3.
- An offset is then **taken off**, not added. Indoors it is the smaller of
  `iLightLevelInteriorMod` (25) and 100 times the largest channel of the cell's ambient
  colour. Outdoors it is 0. That it is the ambient colour is inferred.
- The level is held in 0 to `iLightLevelMax` (300). Then the perk entry point Mod Detection
  Light runs, and the level is rounded to a whole number.
- `GetLightLevel` returns the level times the indoor or outdoor multiplier.

## Stealth points

The level above decides what an observer has noticed. Whether it attacks is a second test, the
stealth point pool. CK wiki "Stealth Points": each target has a pool, like hit points for staying
hidden, and the highest detection value of any aggressive observer works on it. An observer is
aggressive when it is hostile to the target or already fighting. Other observers use the level
alone.

- A positive value drains `value x fCombatStealthPointDrainMult` points per second (3).
- The pool refills only while the target is not noticed, after
  `fCombatStealthPointRegenAlertWaitTime` seconds (10). The rate is `fCombatStealthPointRegenMin`
  (5) per second, or `fCombatStealthPointRegenMult` (0.2) per point below zero when that is
  more, up to `fCombatStealthPointMax` (100).
- A value at or over `iCombatStealthPointDetectionThreshold` (25), or
  `iCombatStealthPointSneakDetectionThreshold` (70) while sneaking, detects at once and empties
  the pool.
- At 0 points the target is detected, and it stays so by the rules of
  [keeping a combat target](#keeping-a-combat-target). Until the pool is full again, any positive
  value detects the target at once.
- When the target lands a blow, its pool waits `fCombatStealthPointRegenAttackedWaitTime` (15)
  before it refills, and holds at most 50 points.
- A detection event holds the refill for `fCombatStealthPointRegenDetectedEventWaitTime` (10).

## Keeping a combat target

In the game, each combat group keeps one record per target. It holds the best detection value
any member has now, the target's stealth points, which start at 99, and two states: noticed
and lost.

```mermaid
stateDiagram-v2
    [*] --> Hidden
    Hidden --> Noticed: a sighting counts
    Noticed --> Noticed: a sighting counts
    Noticed --> Lost: 10 s after the last known position stopped moving
    Lost --> Noticed: a sighting counts
    Lost --> [*]: 30 s lost, target dropped
```

- A sighting counts when the value is above 0 and either the points are 0 or the value is over
  the threshold: 25 for a standing target and 70 for a sneaking one. It sets the points to 0
  and stores the time and the target's true position.
- Every 0.1 s, a value above 0 takes `value * 3 * seconds` off the points.
- For 10 s after a counting sighting, while the target stays within 768 units of where it was
  seen, the group's last known position follows the target's true position. This holds even
  when the value is 0 or less. It is the main reason a fighter keeps a target that steps into
  the dark.
- The target is lost when one of these holds:
  1. 10 s pass after the last known position stopped following. So a target that stands still
     is kept for about 20 s.
  2. The value is below 0, a member has the target in its view cone with a line of sight, and
     the target is no longer noticed or is invisible.
  3. The value is below 0, the target is not noticed, and a member within 256 units of the
     last known position has a clear line to it.
  4. The value is positive but does not count.
- The points refill only while the target is lost: 5 per second, or 0.2 per point of value
  below 0 when that is more. The refill waits 10 s after the target was lost, and the
  [waits](#stealth-points) after an attack or a detection event.
- A member hit by the target caps the points at 50 and adds the attacker's position as a
  place to search. It does not force a sighting. A detection event caps the points at 75 and
  adds a place to search.
- The group searches only when every target on its list is lost and a member is engaged on at
  least one. `GetCombatState` returns 2 during the search. The search ends when any target is
  no longer lost. A line plays when a target is found again and when one is dropped.
- A lost target is dropped after 30 s. One with engaged members also needs 60 s with no member
  within 4,096 units.
- A member below the high process level counts every group target within 4,096 units as
  detected.

A hostility reaction, such as starting combat, runs on every detection result of 0 or more.
That includes 0, an event heard and not seen. A teammate further than 4,000 units from the
player is skipped for one of the reasons. An actor whose warning turns into an attack detects
its target at 100 with a line of sight.

## Sneak training

A crouched target trains Sneak while it stays hidden. The target earns `fSkillUsageSneakPerSecond`
skill uses (0.625) per second when an observer within about 45 feet tracks it and no observer has
detected it. UESP "Skyrim:Leveling" gives the rate and the range ("within ~45 feet"). UESP also
lists 2.5 uses for becoming hidden.

## Condition functions

Three functions read a detection snapshot. Indices are the stored numbers from xEdit. The
Creation Kit adds 4096 to each.

| Stored | Creation Kit | Name | Parameter | Returns |
| --- | --- | --- | --- | --- |
| 1 | 4097 | `GetDistance` | a reference | World units between run-on and parameter |
| 27 | 4123 | `GetLineOfSight` | a reference | 1 if the run-on's sight line to it is clear |
| 45 | 4141 | `GetDetected` | an actor | 1 if the run-on actor has detected it |

The run-on reference asks about the parameter: `[Observer].GetDetected Target`. Detection is not
symmetric. A guard may see the player while the player does not know it is there. Asking about a
reversed pair, which is not tracked, fails as unavailable. An untracked pair is not an undetected
one. See [condition evaluation](../scripting/conditions.md).

When an actor in combat loses a target that perception was tracking, it goes to the stored
position. `GetCombatState` then returns 2, "Searching". Combat music keeps playing while an actor
searches.
