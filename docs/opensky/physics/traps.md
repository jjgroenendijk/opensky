---
type: Subsystem
title: Traps, enable parents, and hazards
description: How OpenSky runs shipped trap scripts, resolves XESP enable parents, covers the trap native census, and runs the hazard runtime for PHZD placed hazards.
tags: [engine, scripting, magic, streaming]
---

# Traps, enable parents, and hazards

The game's rules are on [the Skyrim page](../../skyrim/physics/traps.md). OpenSky runs the vanilla
trap scripts as shipped. It adds no trap rules of its own.

## Enable parents

OpenSky resolves the effective state of a reference with an enable parent in `XESP` like this:

1. No `XESP`, or the parent cannot be found: the reference's own state. That is its runtime
   enable state if a script set one, else the opposite of its initially-disabled flag.
2. The parent was found: the parent's effective state, inverted when flag 0x01 ("set enable
   state to opposite of parent") is set. A chain resolves to its root, up to 16 links.

The cell build counts a disabled reference as "disabled", apart from a reference a script
disabled.

Parents are looked up among the cell's own references and actors and, for an exterior cell, every
persistent reference and actor of the worldspace. A parent elsewhere, such as in another interior,
is counted as unresolved and the child keeps its own state. Papyrus `IsEnabled` uses the same rule
over resident references.

When a reference's enable state changes, every resident cell with a reference or hazard that
names it as `XESP` parent is rebuilt. This is the cascade that makes a fire trap's flames
appear when its plate enables their parent.

## Native census

`TrapScriptCensusRealDataTests` lists every native that the shipped trap and trigger scripts
call: every script named `trap*`, plus `pressureplate`, `pressurereleaseplate`, `tripwire`,
`darttrap`, `bladetrap`, `bladetraphit`, `macetrap`, `swingingwalltrap`, `hazard`,
`hazardbase`, `magicplacehazard`, and `defaultbipressureplate`. The test fails on any native
the registry does not hold.

Implemented for traps:

| Native | Behavior |
| --- | --- |
| `ObjectReference.GetTriggerObjectCount` | Actors standing in the volume, from the trigger enter and leave events |
| `ObjectReference.ProcessTrapHit` | Takes the damage off the receiver's Health, knocks it back, and staggers it |
| `ObjectReference.PlaceAtMe` | Spawns a hazard, detonates an explosion, or places an object, see below |
| `ObjectReference.ApplyHavokImpulse` | Pushes the receiver's simulated body |
| `ObjectReference.PushActorAway` | Knocks the actor argument back, away from the receiver |
| `ObjectReference.SetMotionType` | Makes the receiver's collision simulate or hold, see below |
| `ObjectReference.Reset` | Puts an object back at its plugin place, see below |
| `Weapon.Fire` | Fires an arrow or dart from a reference, see below |
| `ObjectReference.GetBaseObject` | The base form |
| `ObjectReference.GetNthLinkedRef` | Follows the untagged `XLKR` link n times |
| `ObjectReference.GetAngleX`, `GetAngleZ` | Rotation about X or Z, in degrees |
| `ObjectReference.IsLockBroken` | Always false: OpenSky never breaks a lock |
| `Utility.GetCurrentRealTime` | Seconds since the app started; a frozen or background frame counts at most 0.1 s |
| `FormList.GetSize`, `FormList.GetAt` | The list's plugin entries. A nested list is one entry, and a runtime `AddForm` is not seen |

Without a running game (the CLI and the package tests) the world natives above are
traced stubs too.

A trap whose mesh names a behaviour graph runs it, and the animation natives drive that
graph ([object animation](../animation/object-animation.md)). For a trap without a graph,
`WaitForAnimationEvent` waits one second of real time, then answers true. A thresher repeats
`PlayAnimation` and `WaitForAnimationEvent` while its cell is loaded. An instant answer
would run that loop thousands of times in each frame.

Traced stubs answer the type's empty value and count as stubbed in the Papyrus tally, so the
script runs on:

- Destruction: `ClearDestruction`, `DamageObject`, `SetDestroyed`,
  `GetCurrentDestructionStage` (0, intact).
- Effects and feedback: `Game.ShakeCamera`, `Sound.Play`, `EffectShader.Play`, `Say`,
  `Message.Show`.
- Animation: `SetAnimationVariableFloat`,
  `GetAnimationVariableFloat` (0), `Form.RegisterForAnimationEvent` (true),
  `Form.UnregisterForAnimationEvent`.
- Records and world: `AddItem`, `BlockActivation`, `CreateDetectionEvent`,
  `CalculateEncounterLevel` (1), `GetActorOwner`, `GetFactionOwner`,
  `GetParentCell` (None), `SetNoFavorAllowed`,
  `FormList.HasForm` (false), `Actor.GetEquippedItemType` (0),
  `Cell.IsAttached` (true).

## Placing with PlaceAtMe

`ObjectReference.PlaceAtMe(form, count)` places `count` copies of `form` at the receiver. A `HAZD`
hazard spawns at the receiver and lives out its lifetime; the call answers the last spawned hazard.
An `EXPL` explosion detonates at the receiver, and the call answers the last one, so the script can
set an actor cause on it before the hit. A hazard takes the receiver's position, not its rotation.
A `PROJ` projectile flies from the receiver along its heading and pitch, with its own key as its
shooter, so a script can set the cause that a struck actor reacts to.

Any other base becomes `count` spawned references at the receiver's position and rotation, and
the call answers the last one. A spawn is saved and built like a dropped item, so an actor base
places an actor. `PlaceActorAtMe(base, levelMod, zone)` places one actor the same way, and a leveled
actor rolls with the level modifier as its difficulty. It does not read the encounter zone.

## Impulses and pushback

`ApplyHavokImpulse(x, y, z, magnitude)` pushes the receiver's dynamic body with the unit direction
times the magnitude. OpenSky normalizes the vector first, and a zero-length vector fails, as the CK
wiki says. Papyrus gives the impulse in Havok units, so OpenSky scales it by 69.99 game units per
metre. A reference with no dynamic body does not move.

`ProcessTrapHit(trap, damage, pushback, xVel, yVel, zVel, xPos, yPos, zPos, material,
stagger)` knocks the hit actor back at `pushback` units per second, along the trap's velocity.
With no velocity it pushes away from the trap. A stagger above 0 staggers the actor with that
magnitude, at most 1, through the same path a stagger spell takes.

`PushActorAway(actor, force)` knocks the actor down away from the receiver, as the CK wiki
describes. An actor with no ragdoll, and the player, slide on the capsule at the same speed.

The knockback is horizontal, is capped at 1500 units per second, and fades on the ground in
about one second. The player slides on the walk capsule. An NPC that is walking takes the push
on its walk capsule. A standing NPC slides on a capsule of its own until the push drops below
5 units per second on the ground, or for at most 3 seconds, and then stands where it stopped.

[WARNING] The trap pushback scale is not confirmed against the game.

## Motion type

`SetMotionType(type, allowActivate)` sets whether a reference's collision simulates. The
values are the CK wiki's, on the Skyrim page: 1, 2, 3, and 6 simulate, 4 and 5 hold. 7 is for
characters and fails. The choice is stored on the reference,
saved in the `RMOT` chunk ([save format](../formats/save.md)), and read by the next build
of its cell:

- Dynamic: every body in the model with a positive mass and a known motion number simulates, also a
  keyframed one.
- Keyframed and fixed: no body simulates. A body that was moving keeps the pose it has now. The
  [local map](../../skyrim/ui/local-map.md) measures a fixed one only.

The rebuild of a shipped trap's objects takes a few frames, so the impulse can reach
the object before its body exists; the body falls under gravity anyway.

`allowActivate` is not read: a body made dynamic falls at once.

## Reset

`Reset(target)` on an object drops the moves a script or physics made, drops the motion type,
and removes the simulated body, so the next build places the object where its plugin put it.
With a target it stands at the target instead. Every shipped trap calls it in `onReset`.

Other state stays, and `Reset` on an actor stays a traced stub.

## Firing a weapon

OpenSky fires the ammo's
projectile from the weapon's launch node, else from the source's position, level, along its
heading (its rotation about Z). The launch node is the weapon's `NNAM` for an embedded weapon,
else `ProjectileNode`, then `##ProjectileNode`
([weapons](../items/item-records.md)). OpenSky finds the node only on a source whose
behaviour graph runs, such as a ballista that turns. The
X and Y rotations are not used, from the observed data on the Skyrim page.

Effect weapons that some traps fire for a hit effect, such
as `BladeTrapHit`, fire the same way when their ammo has a ballistic projectile.

## Hazards

A `PHZD` places a `HAZD` hazard ([hazard records](../magic/hazards.md)). A cell build keeps the
enabled `PHZD` and `PGRE` records of the cell. The hazard runtime holds the hazards while the cell
is live and replaces them when the cell is rebuilt.

| `HAZD DATA` field | Use |
| --- | --- |
| Radius | A placed hazard reaches an actor whose feet are within this 3D distance. A spawned one tests the capsule |
| Target interval | A placed hazard tests every actor inside once per interval, on one clock. A spawned one hits an actor on entering, then once per interval while inside. At least 0.1 s |
| Lifetime | Only a spawned hazard expires. A placed one lasts while its cell is live and enabled |
| Limit | The most live copies the player may have spawned; the oldest goes first. 0 is no limit |
| Flag 0x01 | Affects the player only |
| Spell | Applied through the spell-hit path, sourced to the hazard |

OpenSky follows the rules on the Skyrim page for a placed hazard. It runs the first test as soon as
the hazard is placed. The hazard record stands in for the temporary caster, so a hit is sourced to
the `HAZD` and not to the placed reference. Flag `0x10` puts the hazard on the ground below it, by a
ray, as the Skyrim page says. A spawned hazard keeps the capsule test, hits on
entering and then once per interval, and is sourced to itself. A hit goes through the same path as a
landed spell, so resistances, death, and the actor's health work as for any spell. Hazards step on
world time and stop while a menu pauses the world.

## Spawned hazards

A spawned hazard expires after its lifetime. The record's limit counts only the player's
hazards. How it shows is on [hazards in OpenSky](../magic/hazards.md#looks).

## Activate parents

A trap does not listen to its plate through a linked reference. It names the plate as an activate
parent, as the Skyrim page says. When the
plate's script calls `Activate(self)`, every resident reference that names the plate is
activated too, with the plate as the activator, and so on down the chain. Each reference is
activated once per chain, so a loop of parents ends.

The trap test cell agrees with this:
its pressure plate names no linked reference, and one reference names the plate through `XAPR`.

## Disarming

A tripwire or pressure plate is activated with the use key like any activator. The press
reaches the reference's scripts as `OnActivate`, and the shipped script decides whether it
disarms. OpenSky adds no disarm rule. A spent trap is a script state too: a tripwire stays in
`active` after it fires, and a plate goes to `DoNothing` while an actor stands on it.

## Trap contact

A trap whose scripts handle `OnTrapHitStart`, `OnTrapHit`, or `OnTrapHitStop` is checked every
frame while its animation graph runs. At cell build, each rigid mesh that a rig bone moves gives
15 sample points: the corners, face centres, and centre of its bounds, in that bone's space. A
trap with no such mesh uses its bone origins instead. Each frame the current pose moves the
points. A point that moves faster than a minimum speed and comes close to an actor's capsule hits
that actor.

The events and their order are on the Skyrim page. The velocity argument is the point's velocity
over the last frame. The material argument is 0, and the motion type is keyframed.

OpenSky measures mesh points against capsules. A swinging blade's only bone is
its pivot, which turns but does not move, so bone origins alone never hit. The reach, minimum
speed, and repeat interval are OpenSky's own numbers; no open source gives the game's.
