---
type: Game Behaviour
title: Projectiles
description: What PROJ gravity means and the census that settles it, the flight model, the range settings, and what an impact does.
tags: [engine, combat, archery, projectiles, proj, gmst, magic]
---

# Projectiles

Arrows and spell projectiles fly through one pipeline. How a bow shot starts is on the
[archery](archery.md) page, and how a spell is cast on the [magic](../magic/active-effects.md) page.
The `PROJ` record is on the [item records](../formats/item-records.md) page.

## PROJ gravity is a multiplier

Neither UESP nor xEdit gives the unit of the `PROJ` `DATA` `gravity` field. UESP
"Skyrim:Archery" only says it is "a gravity value, which determines how quickly the projectile
drops (higher is faster)". Both possible readings fit that.

The install decides it. A census of the 134 `PROJ` records in `Skyrim.esm` by `DATA` type:

| Type | Count | `gravity` min / max / mean | `speed` min / max / mean |
| --- | --- | --- | --- |
| missile | 50 | 0.000 / 20000.000 / 400.293 | 32 / 99999 / 3910 |
| lobber | 6 | 0.000 / 0.000 / 0.000 | 1000 / 1000 / 1000 |
| beam | 12 | 0.000 / 0.000 / 0.000 | 1000 / 90000 / 29250 |
| flame | 17 | 0.000 / 0.000 / 0.000 | 0 / 20000 / 4294 |
| cone | 29 | 0.000 / 0.000 / 0.000 | 20 / 4000 / 1362 |
| arrow | 20 | 0.000 / 0.350 / 0.332 | 1000 / 15000 / 3960 |

19 of the 20 arrows have a non-zero `gravity`, and every one is at most 1, while `speed` is in the
thousands. A field no bigger than 1 beside a field in the thousands is a scale factor, not an
acceleration in units per second squared.

The math agrees. The vanilla iron arrow (`IronArrow` to `ArrowIronProjectile`, speed 3600,
gravity 0.350) over 1,000 units of level flight:

- As a multiplier of gravity: `a = 686.38 * 0.35 = 240.2`, `t = 1000 / 3600 = 0.2778 s`, drop
  `= 0.5 * 240.2 * t^2 = 9.27` units.
- As an acceleration: drop `= 0.5 * 0.35 * t^2 = 0.0135` units.

The second is no drop at all. A shipped record does not carry a field that does nothing on every
projectile. So the field is a multiplier.

Two notes on the table. The figures over all types hide this: a few `missile` records have values
in the thousands, which pull the overall mean to 149. The finding is about arrows.

The gravity being multiplied is a constant of its own, 686.37866 units/s² (9.80665 × 69.99125). It
is not the world gravity of characters and loose bodies (686.6), though it is close. NPC aiming
plans with the world gravity times the `PROJ` gravity. The `PROJ` value is used as written, with
two exceptions:

- A Lobber-type projectile always flies with gravity 1.0.
- An arrow's gravity blends toward `fArrowWeakGravity` (1.75) for a weak draw
  ([archery](archery.md)). `fArrowGravityBase`, `fArrowGravityMult`, and `fArrowGravityMin` are
  never read.

## The flight model

There is no drag. Each update the projectile first moves by the velocity it had at the start of the
update, and then gravity times the update time is taken off its vertical speed:

```text
p' = p + v * dt        v' = v + a * dt
```

The game runs this once per frame. The projectile's pitch follows its direction, limited to
±1.553343 rad (about 89 degrees).

A shot ends when it hits something, when its path length passes the shorter of the `PROJ` `range`
and `fVisibleNavmeshMoveDist`, or when [its type](#the-types) ends it. Path length, not straight
distance, because an arrow in an arc has traveled further than it has moved.

## The types

A projectile never hits its shooter or the shooter's mount. Vanilla projectiles turn toward a target
only in kill cameras.

| Type | Flight and collision | End |
| --- | --- | --- |
| Missile, arrow | A sphere of the `PROJ` collision radius, swept along the path. It does not move in its first update | First impact, or a path longer than the range |
| Lobber | A free physics body with the shape of its model, launched at the `PROJ` speed. The range is ignored | Below |
| Beam | One ray, tested at once. Its start stays at the hand each frame | The end of its fade, or 5 s |
| Flame | Four rays. It stays at the caster | 1 s after the last launch |
| Cone | A moving sphere: base radius + path length × spread. It goes through targets | A path longer than the range |

Only a lobber reads the `PROJ` `lifetime`:

- With 0 it lives 90 s. A rune or a mine, with an alternate trigger and a proximity above 0, stays for
  ever. Only a lobber made during play runs out.
- It is launched with gravity 1.0. After that it follows ordinary physics: it bounces and rolls with
  the friction, restitution, and damping of its model. Only its first contact counts as an impact.
- Its speed becomes 0 when that contact is an actor, and it falls. When it touches a surface in its
  first update, it is put just outside the surface and thrown back, mirrored, at the full `PROJ` speed.
- With an explosion and no alternate trigger, it explodes at the first impact. With one, it waits for
  its timer, its proximity test, or a touch by another projectile's trigger body.
- It cannot hit the shooter's side in its first second.

The install has 10 lobbers. Nine are runes. The tenth, `DLC2ExpSpiderOilDecal`, has no model, and no
magic effect uses it. So no vanilla cast or weapon launches a lobber that is not a rune.

The trail of an arrow with speed 1,500 or more is hidden until the arrow has flown 300 units. At its
first impact the trail is removed for good. The trail is every add-on node (`BSValueNode`) below
the root of the model, such as `AddOnNode99` in `ironarrowflight.nif`. Its
shape has no source texture and still draws, in its vertex colours times its base colour.

## What stops a projectile

The collision layer of the `PROJ` decides, with the "collides with" list of its
`COLL` record. A `PROJ` that names no layer gets one by its type:

| Type | Layer |
| --- | --- |
| Arrow | `L_PROJECTILE` (6) |
| Cone | `L_CONEPROJECTILE` (38) |
| Missile, lobber, beam, flame, barrier | `L_SPELL` (7) |

In the vanilla lists, statics, moving statics, ground, terrain, trees, props, clutter, weapons, large
debris, traps, invisible walls, and the body capsule of an actor stop both `L_PROJECTILE` and
`L_SPELL`. Stair helpers, small debris, collision boxes, and `L_TRANSPARENT` stop neither. Only
`L_SPELL` also meets wards, `L_SPELLTRIGGER`, `L_DROPPINGPICK`, and `L_BIPED`.

Some rules come on top of the lists:

- A body with the "no collision" flag, the shooter, the shooter's mount, and a ghost are never hit.
- The two small-transparent layers (26 and 28) stop a lobber, and a missile that has neither the
  `PROJ` flag Hitscan (`0x1`) nor Pass Through Small Transparent (`0x200`). A missile with one of the
  two flags goes through, and so does every arrow, beam, flame, and cone.
- A volume that only reports an overlap, such as a trigger box or water, gives no impact.
- A contact on the trigger layer (12), the projectile zone (23), or the gas trap layer (24) gives no
  impact. It sends the [hit event](../magic/spell-hit-events.md), and the projectile goes on to the
  next contact. A rune is set off in the same way.
- Two flying projectiles do not stop each other.

The contacts of one update are handled from the nearest on. When one is refused and is not a trigger,
such as a ghost, the later ones of that update are not looked at.

### Water

Water stops no arrow and no missile. There is no impact, sound, decal, explosion, or hazard at the
surface, and the shot does not slow down or bend. A shot from under water leaves it in the same way.
A flame's rays pass through too. A beam that goes down stops at the water height of the cell and
hits nothing under it. One that starts under water, or meets placed water, is not cut. A cone makes
a [ripple](../magic/spell-delivery.md).

A lobber and a bounced arrow are free physics bodies, so water acts on them as on loose clutter: they
splash, float or sink, and slow down.

## Range settings

Three settings, from UESP "Skyrim:Archery", section "Range and Trajectory":

| Setting | Default | Meaning |
| --- | --- | --- |
| `f1PArrowTiltUpAngle` | 2 | Degrees the launch direction tilts up in first person |
| `f3PArrowTiltUpAngle` | 2.5 | The same in third person |
| `fVisibleNavmeshMoveDist` | 4096 | Distance past which a shot can no longer hit |

None of the three is a `GMST` record on the local install, and no default INI names them. UESP
calls them "global game settings". They are engine defaults, not data.

Two checks from the same page. UESP says "a weapon with a reach of '1' has a reach of 141 distance
units", which is the same `fCombatDistance` the install gives ([melee combat](melee.md)).
And UESP says most projectile ranges are "measured in the tens of thousands": every vanilla arrow
has `range` 60000, so `fVisibleNavmeshMoveDist` is what really limits a shot.

A crossbow bolt tilts up by `f1PBoltTiltUpAngle` in first person, 1 by default. It is no `GMST` on the
local install. In third person a bolt uses the arrow's `f3PArrowTiltUpAngle`. UESP names a setting
`f3PBoltTiltUpAngle`, but the program has none, so a mod cannot add it.

The kill camera uses the first-person angles, also when the player was in third person. The
[auto-aim turn](assist.md#turning-the-projectile) is counted from the tilted line, so it can take the
tilt away again. A spell leaves without a tilt, but its turn is counted from the line tilted by the
arrow's angle.

The impact sound uses the same `IPCT` chain as footsteps and melee. In the game the impact set
comes from the shot's source: a projectile fired from a weapon uses that weapon's `INAM`, so an
arrow uses its bow's or crossbow's set; otherwise the magic effect's impact set, or the dual-cast
data's set when the spell is dual-cast. `AMMO` has no impact link. The material is the one of the
surface hit: the `MATT` type of the shape struck, for the land that of its
[texture](../formats/land.md#the-material-under-a-point), or for an actor its race's `NAM4`. No
race `NAM5` is used for projectiles. The `IPCT` `NAM2` hazard is placed at the impact, with the
shooter as its creator.

A flame shows one impact per launch, and a concentration spell places hazards at least 0.1 s apart
([flame spells](../magic/flame-spells.md#impacts)). The `speed` of a flame has no effect.

## After the impact

These settings come from `Skyrim.esm`. Their names say what they do; no source gives a formula.

| Setting | Vanilla |
| --- | --- |
| `fCombatMissileStickDepth` | 20 |
| `fAttachedArrowAgeMax` | 10 |
| `iArrowInventoryChance` | 33 |
| `sNoArrows`, `sNoBolts` | text |

UESP "Skyrim:Archery" confirms the 33% chance: "Arrows and bolts that hit an enemy have a 33% chance
of entering their inventory". The Hunter's Discipline perk doubles the chance through the `Mod
Recover Arrow Chance` entry point (21); the shooter's perks multiply the chance.

## A shot that no actor fired

A weapon shot fired by an object, such as a dart trap, carries no cause, also when a script set one
on the object. So nobody is blamed for its hit ([traps](../physics/traps.md#the-cause-of-a-trap)).

## Pick-up, bounce, and stick in the game

Each impact ends in one of four ways: the projectile vanishes, bounces, impales, or sticks. The
[`IPCT` result](../formats/footstep.md) comes first: any result other than default is used as it is.
With the default result a missile vanishes, and an arrow follows the material:

- A material that lets arrows stick holds the arrow. Any other material makes it bounce. With no
  material the arrow vanishes.
- A stuck arrow stays fixed at its place on a fixed body. On any other body, loose or moved by an
  animation, it keeps its place on the struck part and follows it. So an arrow in the leaf of a
  swinging door turns with the door, and one in a load door with a fixed body does not move.
- A stuck or bounced arrow keeps the flight model of its `PROJ`, not the model of its `AMMO`.
- A bolt sticks 5 units deep. Any other ammunition and a spell missile stick 20 units deep.
- Impale acts as stick on anything that is not an actor. On an actor it works only when the struck body
  part is already cut off: the projectile carries that piece, 12 units deep, and flies on.
  Otherwise the projectile is removed. Only `DA09LightBeamImpact01` asks for it, so a player never
  sees it. The ice spike's `MAGFrostBoltImpact02Impale` asks for stick, as an arrow does.
- A bounce turns the arrow into a free physics object. It leaves along its flight direction
  reflected about the surface normal, at a tenth of the `PROJ` speed. A bounced arrow does not
  stick. Example: an arrow with speed 5000 bounces off at 500 units a second.

The body of a bounced arrow is the first rigid body in its flight model. `ironarrowflight.nif` has
a box with half sizes 1.754 × 28.732 × 0.25 units, mass 5, friction 0.5, and restitution 0.4. The
body goes on the clutter collision layer with normal gravity. It leaves without a spin that can be
seen, and tumbles once it touches something. A model without a rigid body cannot bounce, so the
projectile is removed.

### How long an arrow stays

At most 15 arrows and bolts that stuck or bounced stay in the world. A new one removes the one that
finished first. There is no timer. An arrow also goes when its cell unloads, when someone picks it up,
or when the object it sits in is picked up, disabled, deleted, or destroyed. Such an arrow is gone:
it neither drops nor goes into the inventory. None of these removals has a fade.

A stuck spell missile is not counted and has no limit. It bounces when the surface has no physics
body to hold it, and `IceProjectile01.nif` has no rigid body, so it is then removed. Its impact set
asks for stick only on skin, organic, meat, bone, dragon, and metal-skin materials, so the ice
spike vanishes on a wall. Its effects, area, and hazard are the same whatever the result is.

### An arrow in an actor

In the update of the hit, just after the damage, the flying model moves onto the struck bone. It keeps
its angle and loses its body, and the projectile is removed. Dead actors, creatures, and the player
get arrows by the same rule, and so does a spell missile that sticks.

- An actor shows at most 3. A fourth removes the oldest at once, without a fade.
- Each one is removed after 10 seconds of real time. The game looks about once a second.
- On the player and on an actor with full AI processing, the look that finds the 10 seconds passed
  starts a fade of 2 seconds in a straight line. A later look removes the faded arrow, so it goes
  about 12 to 14 seconds after the hit. One update takes off at most 0.1 of the fade.
- The fade runs only while the arrow is drawn. An arrow that was not drawn since its fade began is
  removed at the next look. One that leaves the view in the middle of its fade is gone when it would
  be drawn again.
- One level of AI processing lower, the arrow is removed at the first look after 10 seconds, with no
  fade. At the levels below that no time runs.
- The time does not run on a dead actor. Its arrows stay until a fourth one comes or its model unloads.
- Nothing hangs on a child. A ghost is never hit.
- With the default result the material of the struck body decides. The two metal-skin materials
  make an arrow bounce. Skin, dragon, insect, organic, and skeleton materials hold it.

These are only for show. A stuck arrow also joins the actor's inventory on a roll of 0 to 99 below the
chance. One that bounces, vanishes, or impales never does, nor does a non-playable `AMMO` or a spell
missile.

### Activating a projectile

Activating a projectile in the world needs an actor as the activator:

- With the `PROJ` flag Can Be Disabled (`0x20`), and while the projectile is not disabled yet, it
  is disabled first. Its sound in flight stops, the `PROJ` disable sound plays where it is, and its
  explosion timer and proximity trigger stop, so it never goes off.
- With the `PROJ` flag Can Be Picked Up (`0x40`), the prompt is `sTake`, or `sSteal` when the
  player may not take it, then a new line and the name, then " (count)" when the count is 2 or
  more. `sSteal` holds `<font color='#FF0000'>Steal</font>`, so it shows red. The owner is the
  reference's own, else the one kept from the original reference, else the cell's. The player
  may take it as the owner or as a member of the owning faction at the needed rank. The name is
  the reference's display name, else the `PROJ` `FULL`; with neither the name line is empty. No
  weight or value is shown, because a `PROJ` has none. The `AMMO` is placed where the
  projectile is, with the same rotation, cell, and owner, and the activator activates it. The
  normal theft rules apply. There is no roll. Then the projectile is removed.
- Both steps can run on one activation. With neither flag, the activation does nothing.

A bounced arrow is activated in the same way as a stuck one.

### An arrow on a shield

The shield body is the rigid body in the shield's third-person model, the one its armour addon
names. Nearly every vanilla shield has one, a box or a convex hull. The Iron Shield's box has half
sizes of about 18.9 x 18.9 x 2.2 units. The Spriggan shield has none, so no arrow ever strikes it.
The body hangs on the node the model names, `SHIELD` on the left arm, and follows its animated
position. It is there while the shield is worn, drawn or not, blocking or not. The player's
first-person shield has no such body; the third-person one counts in first person too.

The game finds what an arrow strikes in two steps:

1. The arrow must touch the target's movement capsule. An arrow that crosses only a part of the
   shield outside the capsule flies on. A dead actor, or a creature without a capsule, is touched on
   its bodies.
2. A line along the flight direction starts 256 units before the contact and is 512 units long. The
   nearest body on it is struck, and the hit moves there. It tests the actor's bodies, its held
   weapons, and its shield, but not the quiver. When it meets none, the body part nearest the contact
   is struck, which is never the shield, and the hit moves to the centre of that body.

The struck body also gives the bone a stuck model hangs on. The model keeps its flight angle and moves
in by the stick depth. Nothing sticks to a child.

A struck shield [blocks](melee-damage.md#what-a-block-needs) only when the target is blocking. If not,
the hit is a normal one, with full damage and blood.

The visible impact on an actor comes from the impact data set of the bow or crossbow. A blocked arrow
uses the alternate block material of the shield's record and leaves no blood. Any other uses the
race's skin material. An arrow that stays in the shield hangs on the shield's model and moves with it.

Example: the line meets the shield at 230 units and the chest at 262, so the shield is struck. The
damage after armour is 20, and the block stops half.

| Case | Struck | Damage | Impact |
| --- | --- | --- | --- |
| The target blocks | Shield | 10 | Shield, no blood |
| The target does not block | Shield | 20 | Flesh, blood |
| The same arrow just above the rim, the target blocks | Chest | 20 | Flesh, blood |

Spells, flames, wards, bashes, and melee hits have no test for the shield body.

### A deflected arrow

Only a hit on the shield body can deflect. The chance is rolled whether the target blocks or not;
only the perk's own conditions can ask for a block. The chance is the perk entry point Mod
Shield Deflect Arrow Chance, from 0, at most 100. A deflected arrow bounces, as on a material that
does not hold arrows. The weapon's enchantment and Apply Combat Hit Spell still run, and so does the
damage, less what a [block](melee-damage.md#what-a-block-needs) stops.

Without a deflection, the material of the shield body in the model decides, not the block material of
the record. The two shield materials of `Skyrim.esm`,
for light and heavy shields, let arrows stick. The plain metal materials make them bounce.

## Aim help in the game

The player's projectile turns a little toward a target near the crosshair.

- A target is an actor with full AI processing, alive, and within 1800 units. Its box on the screen
  must overlap a window that reaches 3 percent of half the screen to each side of the centre.
- The shot turns toward it by at most 1 degree in first person, 2 degrees in third person, and 15
  degrees during a kill cam, on each axis. The turn is counted from the tilted line.
- In first person with no target there is no turn. In third person the shot then turns toward the
  point under the crosshair. Flames do not turn, and a beam turns only for its first hit test.
  [Combat assist](assist.md#turning-the-projectile) has the full rule.
- The player's shot gets no lead for a moving target. During a kill cam it is aimed to make up for
  gravity.

Example: in first person a target sits 0.6 degrees to the right of the crosshair. The shot turns the
full 0.6 degrees sideways. At 1.5 degrees to the right, it turns only 1 degree.
