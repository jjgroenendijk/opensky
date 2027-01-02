---
type: Game Behaviour
title: Traps, enable parents, and hazards
description: How vanilla trap scripts work, how XESP enable parents decide what is enabled, what the Creation Kit wiki says the trap natives do, and how PHZD placed hazards test actors.
tags: [engine, scripting, magic, streaming]
---

# Traps, enable parents, and hazards

Vanilla traps are Papyrus scripts. A pressure plate or tripwire is a trigger volume with a
script. When the player walks in, the volume's `OnTriggerEnter` runs, and the script fires the
trap it is linked to through `XLKR`. The trap script plays animations, enables effect
references, and damages whoever it hits.

## Enable parents

A placed reference can name an enable parent in `XESP`
([placed references](../formats/placed-references.md)). The CK wiki ("Enable Parent") says a
child follows its parent, and that `Enable` and `Disable` on a child have no effect.

A disabled reference drops out of rendering, collision, and trigger volumes.

The same rule applies to placed actors (`ACHR`), and a parent can be an actor. The opening of
the game needs both: the second cart horse and both carts start disabled and name the first
horse as their parent.

## Impulses and pushback

The CK wiki
([ApplyHavokImpulse](https://ck.uesp.net/wiki/ApplyHavokImpulse_-_ObjectReference)) says the
vector is normalized first and a zero-length vector fails.

`PushActorAway(actor, force)` knocks the actor down away from the receiver, "as if an explosion
had gone off": each body of its ragdoll gains `force` Havok metres a second
([knockdown](ragdoll.md#knockdown)). A negative force pulls the actor in, as the CK wiki
([PushActorAway](https://ck.uesp.net/wiki/PushActorAway_-_ObjectReference)) notes.

## Motion type

`SetMotionType(type, allowActivate)` sets whether a reference's collision simulates. The
values come from the CK wiki
([SetMotionType](https://ck.uesp.net/wiki/SetMotionType_-_ObjectReference)): 1, 2, 3, and 6
simulate, 4 and 5 hold. 7 is for characters and fails.

The shipped traps use this. `PhysicsTrap` (rock falls) and `MaceTrap` hold their objects when
the cell attaches. When the trap fires they set the objects dynamic and push them down with
`ApplyHavokImpulse(0, 0, -1, 15)`.

## Reset

The CK wiki ([Reset](https://ck.uesp.net/wiki/Reset_-_ObjectReference)) says the game also
resets inventory and resurrects an actor. The reset runs as a later task. A call on None is an
error.

For a reference that is not an actor:

1. The inventory, only for a container:
   - With no quest item inside, the contents go back to the base record. Items a player added are
     gone, base items that were taken are back, and levelled lists are rolled again. A stack that
     belongs to a quest alias stays.
   - With a quest item inside, only the items from levelled lists are removed and rolled again.
   - The objects that the container itself dropped into the world are deleted, except quest items.
     An object that the player put down is not one of them.
2. The place. With no target, the reference goes to its editor place, angles, and cell. That needs a
   persistent reference or a loaded editor cell; otherwise it does not move. With a target, it takes
   only the target's position.
3. The model. In an unloaded cell the model goes away. In a loaded cell a missing model is loaded.

The lock, the open state, the damage and destruction, the enabled state, the scale, the owner, and a
played animation stay as they are. Only the reset of a cell puts the lock, the open state, and the
destruction back.

For an actor, this comes before the place:

- a levelled base is rolled again, and the body is dropped;
- magic effects end, and the graph is reset;
- `Health` is full and the actor is alive;
- the inventory and the worn items are reset, and the marks of its death are cleared.

| Actor with a target | What happens |
| --- | --- |
| Dead, with a body in the world | It fades out in 0.5 s, moves to the position and the cell of the target alive, and fades in |
| Dead, with no body in the world | It moves at once |
| Alive | It takes only the target's position |

Script variables keep their values. `OnReset` is not sent; only the reset of a cell sends it.

## Firing a weapon

`Weapon.Fire(source, ammo)` fires the weapon from a reference
([Fire](https://ck.uesp.net/wiki/Fire_-_Weapon)). Dart traps call it once per linked
reference, and ballistas and crossbow traps from themselves.

In `Pinewatch02` the dart ports on the
west wall are turned +90 degrees about X with a heading of 81 degrees, and those on the east
wall -90 degrees with a heading of 263 degrees. Only the heading points both walls across the
corridor; the full facing points one wall at the ceiling and the other at the floor. The shot
spends no ammunition, and an arrow that misses still sticks. Its damage is the
weapon's base damage plus the ammo's, with no skill or perk term. The weapon's enchantment
applies too, and never runs out of charge: `TrapDartWeapon01` poisons with
`TrapDartPoisonWeapEnch01`. A dart does not explode. Its projectile `TrapDartWooden01` names
`FireBallExp01`, but its explosion flag (`0x02`) is off, and a projectile explodes only with that
flag. Of the 93 vanilla projectiles that name an explosion, 18 have the flag off, such as
`BoundArrowPROJ` and `VoiceFireBreathProjectile01`. The hit
gives the player no crime and no sneak attack.

With no `ammo`, or with a form that is not ammunition, the weapon fires the ammunition that the
source has equipped. Only an actor has any:

| Source | Result |
| --- | --- |
| None, or in an unloaded cell | An error |
| An object, with no `ammo` | Nothing is fired, with no error |
| An actor with no ammunition | Nothing is fired. An arrow on the string is removed |

## The aggressor of a trap's hit

The aggressor that `OnHit` gets is an actor or None. It is never the trap:

| Hit | Aggressor |
| --- | --- |
| An arrow or dart fired by an object | None. The source is the weapon, and the projectile argument is None |
| Contact with a moving trap body | None |
| A magic projectile | The actor who caused it, else None |
| A magic effect that starts on the target | Its caster, or the actor blamed for it. With no such actor, or when it is the target itself, `OnHit` is not sent |
| An explosion, first event | The actor set as its cause, by [`SetActorCause`](../scripting/papyrus-world-reads.md#setactorcause) or by the actor's own projectile, else None |
| An explosion, [second event](../combat/explosions.md#the-onhit-events) on an actor | The owner of the explosion when that is an actor, else None |

### The cause of a trap

The attacker of a hit gets the credit for the damage and the death. The cause that a script sets on
a trap is something else: it only stands in for a missing attacker when the victim reacts.

| Hit | The victim reacts to the cause | Killer |
| --- | --- | --- |
| Arrow or dart fired by a trap | No | None |
| Explosion of such a projectile | Yes | None |
| Other explosion with a cause and no actor as its owner | Yes | None |
| Explosion owned by an actor | Yes, to the owner as the full attacker | The owner |
| Swinging trap body with a cause | Yes | None |

- A weapon shot gets a cause only when an actor shoots it. So the cause of a trap is lost for its
  arrow or dart: no combat, no alarm, no crime, no killer, and no kill count. When a script sets a
  cause on the flying projectile itself, the victim does react to that cause.
- When the projectile explodes, the explosion copies the cause that the trap has at that moment.
- `PlaceAtMe` copies no cause, whatever it places. An explosion, a hazard, or another object that it
  places has no cause until a script sets one on it.
- The object that an explosion places gets the cause of the explosion
  ([what it leaves](../combat/explosions.md#what-it-leaves)).
- The cause of a swinging body is read from the trap after the damage.

A death from a cause alone has no killer: `OnDying` and `OnDeath` get None, there is no murder, and
no kill is counted. The hit that kills still records the assault, because the victim reacts in the
same step.

## Hazards

On the install 369 of the 394 `PHZD` records carry an `XESP` parent: they are trap effects that
wait for their trap. A `PGRE` places a rune that waits on the ground until an actor walks over it.

In the game a placed hazard has no time limit and counts toward no limit. A disable removes it at
once. It hurts every actor in reach ([hazard targets](../magic/hazard-targets.md)). `HAZD` flag
`0x10` drops the hazard to the ground when its model first loads
([hazard records](../formats/hazards.md#phzd-and-pgre)).

The owner of the hazard casts the spell. That is the actor to blame when an explosion placed the
hazard, or the actor that `SetActorCause` sets on it. Without an owner a temporary caster casts it,
not the hazard.

## Activate parents

A trap does not listen to its plate through a linked reference. The trap's `XAPR` field names
the plate as an activate parent ([placed references](../formats/placed-references.md)). The field
meanings come from xEdit's record definitions. The behavior is the
Creation Kit's "Activate Parents" tab as it is commonly described. It is not yet checked against
the CK wiki, which was unreachable when this was written.

## Trap contact

A trap whose scripts handle `OnTrapHitStart`, `OnTrapHit`, or `OnTrapHitStop` reports contact.
Contact counts when a body of the trap on layer 14 (trap) or 16 (gas and clouds) touches the
movement capsule of an actor. The player and NPCs follow the same rule.

- A body on any other layer never hits. The motion type does not matter: a moving, a held, and a
  fixed body all count, and so does a volume without a solid body.
- Ragdoll bodies and hit bodies of the actor never count. An actor whose capsule is not active, such
  as one in a ragdoll, gets no hit. A dead actor causes no events at all.
- An activator can name an interaction keyword in its `KNAM` field; then the actor must have that
  keyword.
- There is no minimum speed. A trap at rest hits too.

Each pair of one trap body and one actor has its own events:

| Moment | Event | `abInitialHit` |
| --- | --- | --- |
| The first contact | `OnTrapHitStart` | false |
| Every 500 ms while the contact lasts, the first time after 500 ms | `OnTrapHit` | true |
| The first movement update without the contact | `OnTrapHitStop` | |

The flag reads the wrong way round, but that is what the scripts get. The vanilla trap script does
its damage in `OnTrapHitStart`. The pair ends with no `OnTrapHitStop` when the body changes to a
layer with no collision, leaves the world, or loses its model.

The arguments:

- The position is in Havok metres.
- The velocity is that of the body's centre of mass, in Havok metres a second. Spin is not added.
  `OnTrapHitStart` gets the plain velocity `v`. `OnTrapHit` gets the velocity of that moment without
  the actor's own movement along it: `v x (1 - (a . v) / |v|^2)`, where `a` is the velocity of the
  actor. When `v` is zero it gets `-a`. A volume without a solid body always gives `-a`.
- `aeMaterial` is the Havok material number of the touched shape part, as a signed 32-bit number.
  0 means none.
- `aeMotionType` is the motion number of the body: 2 sphere, 3 box, 4 keyframed, 5 fixed, 6 thin
  box. A volume without a solid body gives 0.

Example: a blade moves at (4, 0, 0) and the actor walks at (1, 1, 0). A repeat gives
4 x (1 - 4 / 16) = 3, so (3, 0, 0).

An object that the player holds gives the player no push and no damage, but the script events are
sent, with `abInitialHit` false.

The body of an animated trap is a held body. Each physics step gives it the speed that takes it to
its animated bone. Sources for the events: the Creation Kit wiki pages
[OnTrapHit](https://ck.uesp.net/wiki/OnTrapHit_-_ObjectReference) and
[OnTrapHitStart](https://ck.uesp.net/wiki/OnTrapHitStart_-_ObjectReference).
