---
type: Game Behaviour
title: NPC casting
description: The magic loop of an NPC in a fight - the cast chance, the tests, how long a spell is held, the wait after a cast, dual casting, when each kind of spell is used, and how a spell is aimed.
tags: [engine, combat, combat-ai, npc, magic]
---

# NPC casting

An NPC in a fight runs one magic loop for each hand that holds a spell, a staff, or a scroll, beside
its [movement](movement.md). Which spell is in which hand is the [equipment
choice](equipment.md#two-sets). How a spell is rated is on the [AI spell use](../ai/ai-spell-use.md)
page.

$`O`$ is the offensive and $`D_f`$ the defensive multiplier of the [combat
style](../formats/combat-style.md). $`\mathrm{blend}(x, a, b)`$ runs in a
straight line from a at $`x = 0`$ to b at $`x = 1`$. "Radii" is the sum of both bodies' radii.
$`\mathrm{rnd}(a, b)`$ is an even random value from a to b.

## The loop of one hand

This is the rule of a fight. A [UseWeapon package](../ai/use-weapon-procedure.md#attacks) with a
staff does not use it and casts nothing.

```mermaid
flowchart TD
    A[Pass] --> B{Left hand?}
    B -- yes --> C{"Roll 0.33 × the cast chance:<br/>dual cast starts?"}
    B -- no --> D{"Roll the cast chance:<br/>normal cast starts?"}
    C -- yes --> E[Cast]
    C -- no --> D
    D -- yes --> E
    D -- no --> W[Wait 0.25 s]
    W --> A
    E --> A
```

| Spell | Chance per pass |
| --- | --- |
| Attack, fire-and-forget | $`\mathrm{blend}(O, 0.05, 0.75)`$ |
| Attack, concentration | $`\mathrm{blend}(O, 0.25, 1)`$ |
| Every other kind | 1 |

These tests come before the start:

| Test | Fire-and-forget | Concentration |
| --- | --- | --- |
| The hand is not casting, and the graph says it is ready | Yes | Yes |
| The kind's [own test](#kinds-of-spells) | Yes | Yes |
| The predicted aim point is within the maximum range + radii ¹ | Yes | Yes |
| The target is in sight | No | Yes |
| The aim is within 15 degrees to each side, and the path is clear ¹ | No | Yes |
| The cost is below the present value | Yes | Yes |
| The same effect is not already on the target | Yes, but not for attack spells | Yes, but not for attack spells |
| The effect's conditions pass on the target | Yes | Yes |
| The voice does not hold a spell (a staff skips this) | Yes | Yes |

¹ Only for the deliveries Aimed and Target Actor.

The first pass comes at once, when the item is in the hand and the hands are drawn. A new item
starts a fresh loop, without the wait of the old one.

**A charged fire-and-forget spell.** An attack spell is held for a random time from 0.1 s to
$`\mathrm{blend}(O, 1.5, 0.5)`$ s. When the target is nearer than 256 units + radii, the value 1
counts for $`O`$. Every other kind is held for 0.01 s. The spell is then released when the target is
in sight and the [four tests](npc-aim.md#the-tests-before-the-release) pass. Otherwise the NPC tries
again every 0.25 s, and it stands with a charged spell.

**A concentration spell.** An attack spell runs for its charge time plus a random time from 4 s to
$`\mathrm{blend}(O, 4, 10)`$ s. The first check comes after 1 s, then one every 0.25 s. It stops
when the time is over, the target is out of range, the aim is more than 22.5 degrees off to a side,
or the path is blocked. Lost sight alone does not stop it.

**The wait after a cast** exists only for a concentration attack spell. It is
$`\max(0.5, \mathrm{rnd}(0.5, \mathrm{blend}(O, 2.5, 0.5)) - t_\mathrm{charge})`$ s. After every
other cast the next pass comes at once, when the caster has let the spell go. An attack spell then
rolls its chance again. The other kinds are held back by their own tests, and look again every 0.25
s.

Example: $`O`$ is 0.5 and the spell is Firebolt. The chance is 0.4 per pass, so the mean time
between a free hand and the next start is about 0.4 s.

| Cause | What happens to a cast |
| --- | --- |
| The graph's interrupt event, for example in a stagger | All hands stop. The `Magicka` of a charge is [lost in a stagger](../magic/spellcasting.md#the-cast), and comes back otherwise |
| `Magicka` reaches 0 | Every concentration cast stops |
| Staff charge reaches 0 | That staff stops |
| Ward power reaches 0 | The ward stops |
| A new target, a flight, or a new item for the hand | That hand's cast is broken off |
| The item is unequipped or the spell removed | That cast stops |
| Death, unload, bleedout | All casts stop |
| The target is out of range or lost while a spell is charged | The spell is held, not dropped |

### A refused start

| When | What happens |
| --- | --- |
| At the request, for example too little `Magicka` | Nothing is cast or paid. The game performs the hand's cast-interrupt action, and the loop waits 0.25 s. After a failed dual cast the normal cast is rolled in the same pass |
| The graph never raises its begin-cast event | The hand stays busy, with no time limit, until something breaks the cast off |
| The start action is refused after that event | A spell with a charge time is broken off before anything is paid, and the loop passes again at once. A spell without one goes on |
| `Magicka` runs out during the charge | The cast breaks off. What was paid is not given back. The loop passes again at once |
| The spell is lost while it is held ready | The loop waits 0.25 s |
| The release is refused | The cast ends without its spell. The loop passes again at once |

The loop needs a present value above the cost. The request needs at least the cost, and for a
concentration spell any `Magicka` above 0. A failed request starts no pause.

## Staffs and scrolls

They use the same loop, with the same chances, times, and tests. The casting type of the item picks
the column. A staff pays with charge and a scroll with nothing. Both get into the hand by the normal
item path, so their loop starts later than that of a spell.

A scroll is used up at the release. A cast that breaks off earlier keeps it.

| Scrolls before the release | What happens |
| --- | --- |
| One | It is removed, and the hand is empty |
| Two, one in each hand | One is removed, and the hand that cast is empty. The other hand keeps its own |
| Two or more, in one hand | One is removed. The hand keeps the scroll, and the loop goes on |
| Three or more, in both hands | The same |
| One that fills both hands | It is removed, and both hands are empty |
| Two or more of one that fills both hands | One is removed. The hands keep the scroll |

The table holds for the player too.

An emptied hand waits for the next [equipment choice](equipment.md), up to about 1 s.

## Two hands

Each hand has its own loop, so both can cast at the same time. The loops run in the order of the
race's `QNAM` slot list: the right hand first for a Nord, the left hand first for a Breton. Both can
start in the same update. The idle conditions of a hand's spell
only ask that this hand holds a spell. They do not look at the other hand. On a human body:

- While the left hand casts, the right hand can swing. The swing plays with the arm over the casting
  pose, the cast goes on, and the swing hits.
- When the left hand does not cast, the sword makes a normal full-body attack. A new cast cannot
  start until that attack ends.
- Raising the guard breaks off the cast, and no cast can start while the guard is up. An NPC with a
  sword and a spell gets no block entry, so this matters only for a spell in the right hand and a
  shield in the left.

So an NPC with a sword and a spell swings while it charges or holds the spell, and casts between
swings.

## Dual casting

- Only the loop of the left hand rolls it, at 0.33 times the cast chance.
- Both hands must hold the same real spell. A staff or a scroll never dual casts.
- The cost is `fMagicDualCastingCostMult` (2.8) times one cast, and the NPC must have that much
  `Magicka`.
- No perk is needed. The game tests the dual casting perk only for the player.
- It waits until the right hand is free. A concentration cast of the right hand that has run for
  more than 2.5 s is broken off for it.
- It is one cast of the left hand with the two-handed clips, as for the player's own
  [dual cast](../magic/casting-graph.md#a-dual-cast). `IsDualCasting` is 1, and the right hand
  starts nothing while it runs.

## Style, range, and magicka

- **Range.** A mage uses the [ranged movement](ranged-movement.md). Its preferred distance is a
  three-point blend of 1,024, 1,280, and 1,536 units over $`D_f - O`$, plus the radii.
- **Weapon or spell.** The style's magic, staff, shout, melee, ranged, and unarmed multipliers scale
  the scores. Nothing else in the style prefers one of them.
- **Restoring.** `Health` is restored below blend(`Df`, 0, 0.5) of the maximum and `Magicka` below
  blend(`Df`, 0.25, 0.4). The limit of `Stamina` is 0, so it is never restored. Example: `Df` 0.5
  gives 25% `Health` and 32.5% `Magicka`.
- **Magicka kept back.** There is no reserve as such. A spell passes when the budget is above its
  cost, or when 3 s of regeneration is above its cost. The ideal set asks for twice the cost, and
  the cost of a taken spell lowers the budget for later items.

## Kinds of spells

A spell with the delivery Self goes to the caster. A reanimation goes to the dead body. A touch
spell goes to [whoever stands best in front](../magic/spell-delivery.md#touch). Every other spell
goes to the combat target. While the NPC flees, only restore, ward, and invisibility are allowed.

| Kind | When it is cast | Wait or stop |
| --- | --- | --- |
| Attack | Its own wait is over and the NPC can pay. One target, an area, and concentration follow the same rule | See above |
| Heal self, restore `Magicka` | Below the limit above | No other restore for 15 s after `Health`, 10 s after `Magicka`, with [one timer](npc-potions.md#one-pause) for all. A concentration heal lasts at least 2 s and stops 0.25 of the maximum above the limit |
| Heal others | Never on an ally: it has no rule for that | |
| Ward | `Magicka` is above 50%, no ward is active, and a threat is present (below) | Stops 1 s after the threat ends, or below 25% `Magicka` |
| Armour, 30 s or more | The target holds an attack item, at any distance | Not while it is active |
| Armour, shorter | The same, and the target is nearer than its range + radii + 256 units | Stops at the same distance with 512 in place of 256 |
| Cloak | The target is nearer than $`22 \cdot \mathrm{area} + 128`$ units | Stops at $`22 \cdot \mathrm{area} + 384`$ |
| Summon, up to 30 s | The target is engaged, for example seen in the last 3 s | No other summon for 30 s |
| Summon, longer | The caster's group detects its current target now, at any distance | No other summon for 30 s |
| Reanimate | A dead body within 1,024 units whose conditions pass. The highest level wins. A reanimated caster never does it | 30 s |
| Bound weapon | The target is nearer than 1,024 units + the weapon's range, and the weapon beats the best one now | |
| Light | Only while the group [searches](search.md), and it is dark | Stops when that ends |
| Invisibility | Always while fleeing. Otherwise when the target is farther than 1,024 units and a melee weapon is the best item | |
| Paralysis | The target is nearer than the larger of both fighters' ranges + radii + 384 units | 30 s |
| Stagger | The target attacks or casts, or is within 256 units + radii | Stops once it is staggered |
| Disarm | The target holds a weapon that can be disarmed, and is nearer than its reach + 256 units + radii | 30 s |
| Turn undead, banish, command | The cost and the conditions pass, and it is not active yet | |
| Script effect | The same tests | The effect's script AI delay |

The [equipment choice](magic-choice.md#the-test-of-each-kind) tests a ward more simply. The threat
counts only when the cast starts. The foes in the list below must have the caster of the ward as
their combat target, or be the player. A ward threat is one of these:

- a foe within 4,096 units, inside 45 degrees to each side, that swings within 1.5 times its reach;
- such a foe that aims a bow or an attack spell within 15 degrees;
- a [dangerous projectile](#a-dangerous-projectile) on its way.

An NPC never chooses these in a fight: calm, fear, frenzy, rally, telekinesis, detect life, silence,
soul trap, dispel, cure, and slow time. Runes and wall spells have no kind of their own. They are
used only when they carry a direct damage effect that the [table](../ai/ai-spell-use.md#each-effect)
rates.

The loop belongs to combat, so no buff is cast before a fight by these rules. Packages and scripts
can still cast one. Of all kinds, only light is tied to searching.

### A dangerous projectile

A fighter looks for dangerous projectiles in flight at least every 0.25 s and at most every 0.125
s. All of these must hold:

- Its damage is above 0. That is the weapon damage, the instant `Health` damage of its spell, and
  the damage of its impact explosion together. So a projectile that only slows is never dangerous.
- It is no beam and has no hitscan flag. A thrown object that explodes on a timer counts from 0.5 s
  after its launch.
- The fighter did not shoot it.
- It moves toward the fighter: its velocity is less than 90 degrees from the line to the fighter. A
  flame uses the velocity of its shooter, so the flame of a caster that stands still never counts.
- It is within 60 degrees to each side of the fighter's heading, measured flat.
- Its path in the next second touches the body of the fighter, which moves on along its own way for
  that second. The path is a sphere with the `PROJ` collision radius + 16 units. A cone grows with
  its spread. A flame counts as a cone as long as its range.

Hostility, the target of the shooter, the distance, and walls are not tested. So the arrow of a
friend counts too. A waiting rune does not move, so it never counts.

## Aiming a spell

A spell uses the [same aim as an arrow](npc-aim.md): the lead, the noise, the arc, and the
[tests before the release](npc-aim.md#the-tests-before-the-release).

- A spell with an explosion radius above 128 units aims at the feet first.
- A wall in the way is fine when the hit point is within the explosion radius with a clear line to
  the target.
- An actor in the line stops the release. An attack spell ignores that when the actor is an enemy.
- No test looks for allies in the area. An ally beside the target can be hit.
- The aim is fixed at the release. A concentration spell keeps following the target.

The NPC turns and moves while it casts, at the speed of the [casting movement
type](movement.md#moving-while-something-else-runs).

### Aiming at a dead body

A reanimation with the delivery Aimed or Target Actor aims at its body:

- When the body is no longer valid at the start of the cast, the NPC picks again. Valid means dead,
  enabled, and with its conditions passing.
- The NPC asks to turn to the aim point while it has line of sight to the body.
- The aim point is 0.85 × the eye height above the position of the body. It is 0.15 × the eye
  height for an explosion radius above 128 units with a clear line. It is updated every 0.25 s.
- The tests for 15 degrees and a clear path are left out. So the NPC can release before it has
  turned.
- The distance from the launch point to the aim point must be below the maximum range of the spell
  plus the radii of the caster and the combat target.
- A Target Actor spell lands on the body at the release, with no new ray and no new range test. An
  aimed one flies.
