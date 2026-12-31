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
- The body turns until it is within 1 degree of the aim, with every weapon and for every race. The
  attack does not wait for that: it needs only the angles below.
- For a melee attack the target must be within 35 degrees to each side, and also within 0.67 times
  the attack's own strike angle.
- For a bow, a crossbow, or a staff the aim must be within 5 degrees, sideways and up and down. A
  staff is aimed at the target's middle, with no lead. A swing with it must also pass the 0.67
  times the strike angle.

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
  aim is right, and nothing blocks. The 2.0 s count from the moment the graph accepts the draw. The
  aim goes to the target's torso and allows for the target's
  movement and the arrow's speed and gravity. It is worked out again at the release.
- **Staff.** The procedure casts no spell. It treats the staff as a melee weapon and sends the swing
  events of the race's list. A human body with a drawn staff stands in the magic stance, which
  refuses the normal swing and the forward power attack, and most likely the other events of the
  list too. No attack counts, and the actor asks again on every update, with no time limit. So the
  actor most likely stands with the staff ready and faces the target until the package ends. What
  another body does with a staff is not known.
- An attack whose animation does not finish within 10 s is tried again and not counted. For a bow
  the 10 s start at the release.

The actor asks for the bow's draw from the clip mark `weaponDraw` on, while the equip clip still
plays. The graph refuses until it has left the equip state, and the actor asks again on every
update.
When something ends a draw during the 2.0 s, the actor asks for a new one only after they are over.
When a draw ends after the release was asked for, but before the arrow left, the shot does not
count,
and the actor asks again in that update.

Example: the equip clip starts at 0 s. `weaponDraw` is at 0.53 s, the graph accepts the draw at 1.17
s, the bow is drawn at 2.83 s, and the arrow leaves at 3.2 s.

A barrage is a group of attacks. Without "Pause between Barrages?" its size is 1. With it, the size
is random from the minimum up to, but not including, the maximum; two equal values give that number.
After each barrage the actor then waits a random time between Min Pause and Max Pause.

Inside a barrage there is no extra wait. An attack counts as soon as it reaches its hit or its
follow-through, and the next one is asked for in that update. When the animation refuses it, the
actor asks again on every update.

Example: minimum 2, maximum 4, and pauses of 1 to 3 s give 2 or 3 swings, then a wait of 1 to 3 s.

| Input | Effect |
| --- | --- |
| Always Hit? | Melee: the blow hits the target, with no test of distance or angle. Bow: no spread, and the hit goes to the target at the first thing the arrow touches. Another actor in the way takes the hit itself, and an arrow that touches nothing hits nobody. A spell: nothing |
| Do No Damage? | Melee: a hit with 0 damage and 0 stagger. Bow: the hit is left out completely. One hit or shot uses the switch up, and the procedure sets it again on every update. A spell: nothing is left out |
| Hold when Blocked? | No attack while another living actor is nearer than the target and within 10 degrees of the aim, or within 250 units and 90 degrees. There is no time-out |
| Aim Only, Don't Fire? | A bow stays drawn and never fires. A melee attacker never swings. An actor with a staff only aims |
| Always Power Attack? | Only power attacks ([below](#only-power-attacks)) |
| Headtrack Target? | The head follows the target in look slot 5; the slot ends with a hold of 5 s |
| Crouch to Reload? | Never read |

Always Hit and Do No Damage work only outside combat. They touch weapon hits only, as "Allow Combat
Start on hit?" does: a spell that reaches the target in another way follows its normal rules. One
more input after these is a percent chance to block when the target actor swings. No vanilla package
fills it.

### Only power attacks

The list holds the race's power attacks that are no bash and no left-hand attack, have a chance
above 0, and can be paid: stamina above 0, or no stamina cost.

- **An empty list:** the actor performs the action `ActionRightPowerAttack`, and the idle tree picks
  the event. The angle of the strike is not tested. An actor with 0 stamina gets here too, when each
  of its power attacks costs stamina.
  - The normal power attack idles of a human, a Draugr, and a werewolf have the condition "is the
    player". So an NPC with such a body, on foot, finds no idle, and nothing happens. It asks again
    on the next update.
  - A rider, a sprinting actor with the matching sprint perk, a vampire lord, and a netch have idles
    without that condition.
  - An event that is in the race's attack list gives a normal power attack with that entry's values,
    whatever the entry's chance. Example: the mounted right-hand power attack of `NordRace` has
    damage 2.2 and stagger 1. With stamina at 0 or below it is refused.
  - An event that is not in the list has
    [no attack record](../combat/attack-data.md#attack-events-in-the-game). It is not
    confirmed that the procedure counts such an attack.
- **A list in which no attack passes its angle test:** nothing starts, and the actor asks again on
  the next update.
- **A refused action:** the actor also asks again on the next update.

## The target

- With "Allow Combat Start on hit?" false, or a package without that input, the hit starts no fight.
  There is no assault, no crime, and no alarm, the target does not remember its attacker, and it
  does not react to the hit or comment on it.
- Such a hit still has an attacker. The damage, the damage perks, the credit for a kill, the
  stagger, the blood, and the `OnHit` event all name the actor that struck.
- The switch is read from the shooter when the hit lands, and it is off again when the procedure
  ends. An arrow that lands later is a normal attack.
- With it true, the normal rules of an attack apply.
- `OnHit` gives the attacker as `akAggressor` and the weapon as `akSource`, with the unarmed weapon
  for a fist. On an actor `akProjectile` is None, for an arrow too. Example: the Helgen archers
  shoot Lokir with this switch off, and his script kills him only when `akAggressor` is an archer.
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
exception: it is sheathed and unequipped at once when the last barrage is counted. After a failure,
a time-out, a change of package, or 0 barrages it stays in the hand. A human never counts an attack
with a staff, so it most likely never gets there.

After a load the present attack starts from its beginning. The number of attacks and the time go on.

At the Middle-low and Low [process levels](ai-process-levels.md) the actor only travels to the
location.

`Skyrim.esm` holds `fAIUseWeaponDistance` (15,000), but the game never uses it.
