---
type: Game Behaviour
title: UseWeapon procedure
description: "How a package makes an actor attack without a fight: where it stands, which weapon it takes, swings and shots, barrages and pauses, what the switches do, and how the target reacts."
tags: [engine, ai, packages, combat]
---

# UseWeapon procedure

UseWeapon makes an actor swing or shoot at a target without a fight
(<https://ck.uesp.net/wiki/UseWeapon_(Procedure)>). The vanilla `UseWeapon` template puts more steps
round it: travel to the place, find and acquire the weapon, and attack only while the target is
within the trigger radius, 350 by default. "Max Time spent Attacking" is a Wait step beside the
procedure: when it ends, the whole step succeeds, and 0 means for ever. The numbers below are built
into the program.

## Place and facing

- A seated actor gets up first. Then it walks to the use location, inside that location's radius.
- It never walks to the target, also not with a sword. The step tests no melee distance, so a sword
  can swing at the air.
- For a melee attack the target must be within 35 degrees to each side, and also within 0.67 times
  the attack's own strike angle.
- For a bow the aim must be within 5 degrees, sideways and up and down.

## The weapon

- An exact form uses that form. An object type uses the item in the hand when it fits, else the
  first item of the inventory that fits. Target kind 6 means the item already in the hand. Object
  type 18 means no weapon: the actor unequips and fights with its fists.
- For a two-handed weapon, a bow, or a crossbow the left hand is emptied. A bow or crossbow also
  gets fitting ammunition. Without any, the actor waits for ever.
- The actor draws the weapon when it is not drawn.

## Attacks

- **Melee.** The actor must stand still. It takes a random attack of its race's attack list, by the
  attack chances, without bashes and left-hand attacks. An attack that costs stamina needs stamina
  above 0.
- **Bow.** The actor starts the draw and waits 2.0 s. It lets go when the bow is fully drawn, the
  aim is right, and nothing blocks. The aim point allows for the arrow's speed and gravity.
- An attack whose animation does not finish within 10 s is tried again and not counted.

A barrage is a group of attacks. Without "Pause between Barrages?" its size is 1. With it, the size
is random from the minimum up to, but not including, the maximum; two equal values give that number.
After each barrage the actor then waits a random time between Min Pause and Max Pause.

Inside a barrage there is no extra wait. An attack counts as soon as it reaches its hit or its
follow-through, and the next one is asked for in that update. When the animation refuses it, the
actor asks again on every update.

Example: minimum 2, maximum 4, and pauses of 1 to 3 s give 2 or 3 swings, then a wait of 1 to 3 s.

| Input | Effect |
| --- | --- |
| Always Hit? | Melee: the blow hits the target, with no test of distance or angle. Bow: no spread, and the hit goes to the target whatever the arrow touches |
| Do No Damage? | Melee: a hit with 0 damage and 0 stagger. Projectile: the hit is left out completely |
| Hold when Blocked? | No attack while another living actor is nearer than the target and within 10 degrees of the aim, or within 250 units and 90 degrees. There is no time-out |
| Aim Only, Don't Fire? | A bow stays drawn and never fires. A melee attacker never swings |
| Always Power Attack? | Only power attacks ([below](#only-power-attacks)) |
| Headtrack Target? | The head follows the target in look slot 5; the slot ends with a hold of 5 s |
| Crouch to Reload? | Never read |

Always Hit and Do No Damage work only outside combat. One more input after these is a percent chance
to block when the target actor swings. No vanilla package fills it.

### Only power attacks

The list holds the race's power attacks that are no bash and no left-hand attack, have a chance above
0, and can be paid: stamina above 0, or no stamina cost.

- **An empty list:** the actor performs the action `ActionRightPowerAttack` without an attack record.
  The idle tree then picks the animation. The angle of the strike is not tested. An actor with 0
  stamina gets here too, when each of its power attacks costs stamina.
- **A list in which no attack passes its angle test:** nothing starts, and the actor asks again on
  the next update.
- **A refused action:** the actor also asks again on the next update.

## The target

- With "Allow Combat Start on hit?" false, the hit has no known attacker. The target takes the hit,
  but no fight starts, and there is no assault and no crime.
- With it true, the normal rules of an attack apply.
- A dead or disabled target is not tested, and the attacks go on.
- The target may be something that is not an actor. The aim is then the centre of its bounds.

## The end

- **Success:** "Never End?" is false and the number of barrages is done. With "End after this many
  Barrages" 0 it succeeds before the first attack.
- **Failure:** there is no location, no weapon that can be found, no target, or the actor does not
  have the weapon. A missing target fails the step also when "Never End?" is true.
- A weapon input whose type is not a weapon runs for ever and does nothing.
- A target of kind 2 with value 0, the template's default, fails at once. In the vanilla template
  the distance condition is false before that, so the actor most likely just stands at its place.

Afterwards the attack stops, and the look and the heading are let go. The weapon stays in the hand,
and the [package flags](../formats/packages.md#flags) decide whether it is put away. A staff is the
exception: it is sheathed and unequipped.

After a load the present attack starts from its beginning. The number of attacks and the time go on.

At the Middle-low and Low [process levels](ai-process-levels.md) the actor only travels to the
location.

`Skyrim.esm` holds `fAIUseWeaponDistance` (15,000). No use of it was found.
