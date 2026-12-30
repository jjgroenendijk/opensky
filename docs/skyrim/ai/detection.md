---
type: Game Behaviour
title: Perception and detection
description: How an observer sees and hears a target in the game - the detection value, the sneak and noise terms, light level, body points, detection state, stealth points, and how a combat group keeps a target.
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

```math
\begin{aligned}
\text{Detection Value} &= \mathrm{fSneakBaseValue} + \mathrm{Sound} + \mathrm{Visual} + \mathrm{Skill} \\
A &= \left(\frac{\mathrm{range} - \mathrm{distance}}{\mathrm{range}}\right)^2 \\
\mathrm{Skill} &= \mathrm{fSneakSkillMult} \cdot
  (A \cdot \mathrm{Weight} \cdot \mathrm{Noticer} - \mathrm{Sneaking} \cdot \mathrm{Sneaker}) \\
\mathrm{Sound} &= \mathrm{fSneakSoundsMult} \cdot (\mathrm{Action} + \mathrm{Movement}) \cdot A \cdot L
  \cdot (1 + \mathrm{Sleeping} \cdot \mathrm{fSneakSleepBonus}) \\
\mathrm{Visual} &= \mathrm{InViewCone} \cdot A \cdot \mathrm{Moving} \cdot \mathrm{Light}
  \cdot \mathrm{Blindness} \cdot \mathrm{Size}
\end{aligned}
```

- $`A`$ is the attenuation, never below 0.
- The range is `fSneakMaxDistance`, times `fSneakExteriorDistanceMult` for an observer outdoors, times
  `fSneakFlyingDistanceMult` when the observer or the target flies.
- $`L`$ is 1 with line of sight, and `fSneakSoundLosMult` without.

Sound and Visual are never below 0.

The attenuation exponent is 2. The movement-noise base is 12 and the weight coefficient is
0.5. These are game settings with those defaults, and `Skyrim.esm` sets no record for them.

Skill:

- Noticer is the observer's Sneak skill, mapped onto `fSneakPerceptionSkillMin` to
  `fSneakPerceptionSkillMax`: $`\min + (\max - \min) \cdot \mathrm{skill} / 100`$. This is a line,
  not a clamp. The install sets 0 and 100, so Noticer is the skill itself.
- Weight is $`1 + c \cdot k_c + s \cdot k_s + f \cdot k_f`$. $`c`$ is 1 for an observer in combat,
  $`s`$ for a sleeping one, and $`f`$ for one whose combat target is another actor. Otherwise each is
  0. $`k_c`$ is `fSneakAlertMod` (0 on the install), $`k_s`$ is `fSneakSleepMod` (0), and $`k_f`$ is
  `fSneakCombatMod` (-0.4), so only a busy fighter notices less.
- An observer whose running package has type 9 (Ambush) in `PKDT` adds 2.5 to Weight for its
  [ambush target](#ambush-packages). Any other target adds `fSneakAmbushNonTargetMod`: -0.25
  by default, but `Skyrim.esm` sets it to 0.
- Sneaking is 1 for a target in sneak mode, and 0 for any other target. So **a target that
  does not sneak loses nothing for its Sneak skill**. A standing player in plain view is seen
  even in a dark room.
- Sneaker is the target's Sneak skill. For the player it is first
  $`b + k \cdot \mathrm{skill}`$, with `fPlayerDetectionSneakBase` (10) as $`b`$ and
  `fPlayerDetectionSneakMult` (0.4) as $`k`$. Then the perk entry point Modify Detection
  Sneak Skill runs. The same player rule applies to Noticer when the observer is the player.
- Only the observer's part is attenuated.

Sound:

- Movement is $`(12 + 0.5 \cdot \text{equipped weight}) \cdot \text{Movement Noise Mult}`$ while the
  target moves, and 0 while it stands still. A target moves at a speed of 5 units per second or
  more.
- Running is a speed at or above the walk-and-run blend that the jog interpolation sets.
  Running, and sprinting with it, multiplies movement noise by `fSneakRunningMult` (2). There
  is no separate sprint factor, and no crouch or sneak factor on movement noise.
- Action is the sound level of the attack or cast the target makes now, times the whole part
  of `fSneakActionMult`.
- An ambush target is heard as if in line of sight: `fSneakSoundLosMult` is skipped.

Visual:

- InViewCone needs a clear line of sight and a facing angle strictly below 95 degrees. It is
  0 when the target's Invisibility is above 0, so an invisible target can only be heard.
- Moving is
  $`1 + \mathrm{running} \cdot \mathrm{fSneakLightRunMult} + \mathrm{moving} \cdot \mathrm{fSneakLightMoveMult}`$.
  Moving adds 0.01 and running adds 0.2; these are the defaults of two game settings that
  `Skyrim.esm` does not set. A sprinting target that is moving therefore gives 1.21. Then the perk
  entry point Mod Detection Movement runs.
- Light is $`\text{light level} \cdot \mathrm{multiplier} + \mathrm{fDetectionSneakLightMod}`$. The
  multiplier is `fSneakLightMult` indoors and `fSneakLightExteriorMult` outdoors. So a fully dark
  interior still gives 15.
- Blindness is $`(100 - \text{observer Blindness}) / 100`$, and 0 for a sleeping observer.
- Size is 0.5, 1, 1.5, or 2 for a small, normal, large, or very large target.
- Crouching does not change Visual. Sneaking only subtracts the target's Sneaker skill in the
  skill term. Crouching also moves the [body points](body-points.md) down, raises the combat notice
  threshold from 25 to 70, and can change the target's speed.

Rounding: a total above 0 and below 1 becomes 1. A total of 0 or below becomes a negative
whole number; a total between -1 and 0 truncates to 0 and is stored as -1. Any other total
loses its fraction. So sight never gives 0; the value 0 means "noticed an event" (below).

### Ambush packages

The ambush term needs the observer's running package to have type 9 in `PKDT`. Nothing else
turns it on: no procedure, flag, furniture, or location. The observer also gets no test that it
stands inside the package's location.

The target is the ambush target when it stands in the second location of the package, the field
`PLD2`. It holds a kind, a value, and a radius. The normal location `PLDT` and the target `PTDT` are
not read for this. The first rule that fits decides:

1. A package without `PLD2` makes every target the ambush target. So does the kind "near editor
   location" for an observer that has none.
2. The target must be in the same interior cell as the location, or outdoors in the same worldspace.
   Otherwise it does not match.
3. The kind "in cell" matches every target in that interior cell.
4. A location that is an activator with a trigger volume matches a target inside that volume.
5. Any other location is a point, and the target matches when it is near enough to the point.

| Kind | Point |
| --- | --- |
| Near reference | The reference |
| Near linked reference | The linked reference of the observer |
| Object ID, object type | The reference that the running package picked |
| Near package start | Where the package started |
| Near editor location | The editor location of the observer |

A named reference is only a place. Any target near it matches, not only the named one.

The target is near enough up to the radius of `PLD2` plus its own body radius. The height does not
count when the point lies between 30 units below the target's feet and 30 units above its head.
Otherwise the distance is in 3D.

Nothing else changes for the ambush target. The range, the view cone, the light, and the visual
term stay as for any target, and the visual term still needs a real line of sight.

Every package in the three masters and the DLC has type 18 or 19, and the game builds no type 9
package at run time. Vanilla ambushes, such as a draugr in a coffin, use Sleep, Sit, Sandbox, or
Patrol packages, so they never get the term. Only a plugin's type 9 package reaches it.

Worked example: an observer with Sneak 50 runs a type 9 package without `PLD2`.
The player, not sneaking, stands at half the range, so the attenuation is 0.5^2 = 0.25. Weight
is 1 + 2.5 = 3.5, so the observer's part of the skill term is 0.25 *3.5* 50 = 43.75 instead
of 12.5, before `fSneakSkillMult`.

### Range and view cone

- Inside the range the formula always runs. Beyond it, it does not run at all.
- The range is multiplied by 0.75 for an observer in combat when the target is not the player
  and not its combat target. This is a game setting with a default of 0.75.
- More than 60 degrees off the observer's facing, the range for a line of sight shrinks in a
  straight line, down to 0.75 times (indoors) or 0.5 times (outdoors) directly behind. The
  angle is measured to the target's reference position, its feet, not to a body point. The
  60 degrees and the two multipliers are game settings with those defaults.
- The view cone is 190 degrees wide, 95 degrees on each side of the facing. Its visual term
  needs a clear line of sight and an angle strictly below 95 degrees. At the cone edge the
  line-of-sight range factor is about 0.927 indoors and 0.854 outdoors.
- No rule detects a target only because it is in line of sight.

### Detection events

When the sight value is not positive, or the target is out of range, the observer checks the
target's last sound event and its projectiles. [Detection events](detection-events.md)
gives the distances, what makes an event, and the sound levels.

### Light level

- Each actor caches one light value, a float: the total linear scene light at the sample point
  times 100. A total linear light of 1.0 reads as light level 100.
- The sum adds the active light sources. A point light contributes the arithmetic average of its
  red, green and blue channels, times its intensity, times
  $`1 - (\mathrm{distance} / \mathrm{radius})^2`$. A directional light adds its colour with no
  distance falloff. The cell's ambient and directional terms are averaged the same way. The average
  is equal across the three channels. There is no shadow test, no facing term, and no cap on how
  many lights are summed.
- The value is recalculated at most every 0.5 seconds for the player and every 2 seconds for
  another actor. An interior actor recalculates when the timer allows. An exterior actor
  recalculates only after its cache is marked for refresh and the timer allows. Asking for a
  detection reads the cache. `GetLightLevel` marks it for refresh.
- Detection converts the cached value in this order:
  1. Truncate the cached float to a whole number.
  2. An observer with a Night Eye value above 0 multiplies it by 3. That bonus is a game
     setting with a default of 3.
  3. **Take off** an offset. Indoors it is the smaller of `iLightLevelInteriorMod` (25) and
     100 times the largest channel of the cell's ambient colour, truncated. Outdoors it is
     the exterior offset, 0.
  4. Hold the level in 0 to `iLightLevelMax` (300).
  5. Run the perk entry point Mod Detection Light.
  6. Round half up to a whole number.
- The light term of Visual is that level times `fSneakLightMult` (0.33) indoors or
  `fSneakLightExteriorMult` (0.5) outdoors, plus `fDetectionSneakLightMod` (15). It ranges
  from 15 to 114 indoors and from 15 to 165 outdoors.

### Body points

Sight, light, and aiming use four points on the body: the eye, upper, middle, and lower [body
points](body-points.md). Light is sampled at the middle point, and the observer's sight starts at
its own eye point.

### GetLightLevel

`Actor.GetLightLevel()` returns a float. It reads the actor's cached light value, subtracts the
same interior or exterior offset, clamps to 0 through `iLightLevelMax` (300), and multiplies by
`fSneakLightMult` (0.33) indoors or `fSneakLightExteriorMult` (0.5) outdoors.

- Its range is 0 to 99 indoors and 0 to 150 outdoors. The Creation Kit wiki's 0 to 150 is the
  outdoor maximum.
- It returns 0 when the actor has no active process data.
- It does not include the observer's Night Eye multiplier, the Mod Detection Light perk,
  rounding, or the +15 constant. Its units are the scaled light level, without the 100
  multiplier.
- Calling it marks the cached light for recalculation. A detection query does not.

## Detection state

The game does not keep a per-pair awareness level from unaware through suspicious to detected.
Each observer and target pair has a detection state record, and the detection value is
recomputed directly from the formula, without accumulating.

The record stores the current integer detection value, initialized to -1000, whether the target
is in the view cone with line of sight, whether a wider line of sight succeeded, which [body
point](body-points.md) the line-of-sight sweep hit, and timestamps and positions for the last
line-of-sight success, the last positive detection and the last value of zero.

- A positive value means the target is seen.
- A value of 0 means the observer heard a sound event or found a projectile. The record stores
  that event position.
- A negative value means the target is not seen.
- `GetDetected` is true when the pair's fresh detection value is above 0.
- Normal freshness is 1 to 2 seconds and complex freshness is 2.5 to 5 seconds. The state
  expires after 30 seconds ([detection schedule](detection-schedule.md)).
- A sight result of 0 or below becomes a negative whole number, and a result between -1 and 0
  is stored as -1. A result above 0 and below 1 becomes 1.

The observable state is the sign of the pair's detection value, the combat group's noticed and
lost flags and stealth pool, and the actor's combat state: 0 not fighting, 1 fighting, 2
searching. There is no separate suspicious state and no gradual level.

## Stealth points

A positive detection value means an observer noticed the target. Whether it attacks is a second
test, the stealth point pool. CK wiki "Stealth Points": each target has a pool, like hit points
for staying hidden, and the highest detection value of any aggressive observer works on it. An
observer is aggressive when it is hostile to the target or already fighting. Other observers
use the detection value alone.

- The pool starts at 99 and caps at `fCombatStealthPointMax` (100), a game setting whose
  default is 100.
- Every 0.1 seconds, the pool of a target with a positive or zero detection value loses
  `value x fCombatStealthPointDrainMult` points per second (3).
- The pool refills only while the target is lost, after
  `fCombatStealthPointRegenAlertWaitTime` seconds (10). The rate is `fCombatStealthPointRegenMin`
  (5) per second, or `fCombatStealthPointRegenMult` (0.2) per point below zero when that is
  more, up to `fCombatStealthPointMax` (100).
- A positive value counts as a sighting when the pool is already 0, or when the value is
  above the notice threshold. The threshold is `iCombatStealthPointDetectionThreshold` (25)
  for a standing target and 70 while sneaking. A value at or below the threshold while the
  pool remains above 0 does not count as a sighting yet.
- When a sighting counts, the pool is set to 0, the target is marked noticed, its true
  position and time are stored, and the line-of-sight position is stored when line of sight
  is clear.
- At 0 points the target is detected, and it stays so by the rules of
  [keeping a combat target](#keeping-a-combat-target). Until the pool is full again, any positive
  value detects the target at once.
- When the target lands a blow, its pool waits `fCombatStealthPointRegenAttackedWaitTime` (15)
  before it refills, and holds at most 50 points.
- A detection event holds the refill for `fCombatStealthPointRegenDetectedEventWaitTime` (10).

## Keeping a combat target

In the game, each combat group keeps one record per target. It holds the best detection value
any member has now, the target's stealth points, which start at 99, and two states: noticed
and lost. A target on the list is not always a detected one: some get there
[without being noticed](../combat/loop.md#who-is-on-the-target-list).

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
- Every 0.1 s, a positive or zero value takes $`\mathrm{value} \cdot 3 \cdot \mathrm{seconds}`$ off
  the points.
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
  5. The target was never seen, and the value is 0 or less.
- The points refill only while the target is lost: 5 per second, or 0.2 per point of value
  below 0 when that is more. The refill waits 10 s after the target was alerted or lost, and
  the [waits](#stealth-points) after an attack or a detection event.
- A member hit by the target caps the points at 50 and adds the attacker's position as a
  place to search. It does not force a sighting. A detection event caps the points at 75 and
  adds a place to search.
- The group searches only when every target on its list is lost and a member is engaged on at
  least one. `GetCombatState` returns 2 during the search. The search ends when any target is
  no longer lost. A line plays when a target is found again and when one is dropped.
- A lost target is dropped after 30 s. One with engaged members is dropped after 60 s, and only
  with no member within 4,096 units. When every member flees, 30 s is enough at any distance.
  During a search, a target is also dropped when its points reach 100. A target that is dead,
  dying, unconscious, disabled, or deleted is dropped at the next check. An engaged member is one,
  other than the player, that has the target as its current target. The times are played time ([the
  full table](../combat/detection-dialogue.md#when-a-group-drops-a-target)).

### Members below the High process level

A group member at the High [process level](ai-process-levels.md) gives its real detection value. A
member below it does not. For the group's best detection value of one target it counts like this:

| Member | Target | Value from this member |
| --- | --- | --- |
| High | Any | The real detection value |
| Below High | High | None |
| Below High | Below High, under 4,096 units | 1, so detected |
| Below High | Below High, farther away | None |

A second step, [once per second](detection-schedule.md#group-members-below-high), updates what the
group knows about the target. There each member below High reports
every group target closer than 4,096 units as seen, with value 100 and a clear line of sight. The
level of the target does not matter in this step.

Example: a bandit below High is 2,000 units from a target at High. It adds nothing to the best
value, but in the second step it reports the target as seen.

### Results of 0 or more

A hostility reaction, such as starting combat, runs on every detection result of 0 or more.
That includes 0, an event heard and not seen. A teammate further than 4,000 units from the
player is skipped for one of the reasons. An actor whose warning turns into an attack sets
its detection value to 100 with line of sight.

## Sneak training

The player earns `fSkillUsageSneakPerSecond` skill uses (0.625) in each second in which all of this
is true:

- The player sneaks, does not swim, and does not ride. This is when the
  [sneak eye](../ui/hud.md#the-sneak-eye) shows.
- **Not in combat:** the player moves at 5 units a second or more, the best detection value of the
  counted actors is below 0 and above -1000, and at least one of them has the player in view.
- **In combat:** the target value of the sneak eye is from 1 to 99. Standing still counts too.

The counted actors are the ones of the sneak eye.

Becoming hidden in combat gives 2.5 uses more:

- It counts at the moment the shown number of the sneak eye reaches 0 from above 0. That is when
  "HIDDEN" appears. The player must be in combat at that moment. Outside combat it gives nothing.
- There is no waiting time and no distance test. It can happen each time the eye closes fully.
- Starting to sneak while already hidden gives nothing, because the shown number is then set at
  once.

UESP "Skyrim:Leveling" gives the same two numbers. Its range of "within ~45 feet" does not exist:
the game never reads its setting for a distance.

## Condition functions

A script's line of sight registration with the player as viewer starts at the camera and does not
use the body points ([registrations](../scripting/papyrus-registrations.md#line-of-sight)).

Three functions read a detection snapshot. Indices are the stored numbers from xEdit. The
Creation Kit adds 4096 to each.

| Stored | Creation Kit | Name | Parameter | Returns |
| --- | --- | --- | --- | --- |
| 1 | 4097 | `GetDistance` | a reference | World units between run-on and parameter |
| 27 | 4123 | `GetLineOfSight` | a reference | 1 if the run-on's sight line to it is clear |
| 45 | 4141 | `GetDetected` | an actor | 1 if the run-on actor's fresh detection value for it is above 0 |

The run-on reference asks about the parameter: `[Observer].GetDetected Target`. Detection is not
symmetric. A guard may see the player while the player does not know it is there. Asking about a
reversed pair, which is not tracked, fails as unavailable. An untracked pair is not an undetected
one. See [condition evaluation](../scripting/conditions.md).

When an actor in combat loses a target that perception was tracking, it goes to the stored
position. `GetCombatState` then returns 2, "Searching". Combat music keeps playing while an actor
searches.
