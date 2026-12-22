---
type: Game Behaviour
title: Combat loop
description: What the records and the wiki say about a fight - the Ignore Combat flag, summons under their caster's control, the detection interval, the target list and how a target is chosen, the help check for an assisting actor, and the cap on stuck arrows.
tags: [engine, combat, hostility, combat-ai, npc, music, persistence]
---

# Combat loop

## Combat state is derived

The Creation Kit wiki says an actor whose current AI package has the Ignore Combat flag does not
fight or flee, but still counts as in combat for condition functions
(<https://ck.uesp.net/wiki/Package_Flags>).

## Allies

The CK wiki puts a summoned or reanimated actor "under the caster's control".

## NPC foes

The game checks detection every 1 to 2 seconds per
actor ([detection](../ai/detection-schedule.md#who-runs-detection-in-the-game)). Each High-level actor
runs its own detection pass. The game waits 2.5 to 5 seconds when the scene counts as complex.

An NPC and the player get on a target list, and are chosen from it, by the same rules.

## Who is on the target list

An actor and its allies in a fight form a combat group, and the group shares one target list. An
actor gets on the list in four ways:

1. Detection: a member's own [detection](../ai/detection.md) result for a hostile actor is 0 or
   more, so it was at least noticed. A negative result never adds anyone.
2. Attack: the actor hits a member with a weapon, a projectile, or a hostile magic effect. The
   member does not need to detect it.
3. Joining: an actor that joins an ally's fight shares the group's whole list, with targets it
   never noticed.
4. A direct start of combat, by a script, a crime, an alarm, or a warning that turns into an attack.

Being hostile alone puts nobody on the list. For example, a bandit is hostile to the player but has
not noticed the player. A guard attacks the bandit. The bandit fights the guard, and the player is
no target. Every member must be able to be hostile to a new target, or the target is refused.

A new record starts unseen, with 99 stealth points. The game asks the group's High-level members
for a detection check of it at once.

A hit adds the attacker while the hit is processed, and starts combat for a victim that was not
fighting. The attacker is not added when the victim is dead or is the attacker itself, when the
weapon has the Non-hostile flag, or when the attacker is a friend or an ally of the victim and is
not Frenzied. The player's blows on friends and allies go through the
[friendly fire](../ai/hostility.md#friendly-fire) count first.

An actor that starts combat with another one, without a hit, puts only that one on its own list. The
other is not alerted, and adds the attacker by one of the four ways.

A target leaves the list by the rules of
[keeping a combat target](../ai/detection.md#keeping-a-combat-target).

## Which target an actor chooses

An actor chooses again more than 1 second after a choice that kept its target, and more than 3
seconds after one that changed it. Every choice starts the time again. It chooses at once when it
has no target, or when its target is dead, unconscious, disabled, deleted, or off the list. A hit, a
new target on the list, losing sight of the target, and a target that starts to flee do not make it
choose. When no target can be chosen, combat ends, after a running swing or bash has finished.

Two kinds of targets are not allowed:

- a target in another encounter zone, unless the actor's zone has the "Disable Combat Boundary"
  flag. All places without a zone count as one zone. An INI setting turns this rule off;
- a child, when the actor is commanded, such as a summon.

A target counts as detected when the group's best value for it is above 0, its stealth points are 0,
and it is not lost. The current target also counts while it is still noticed. When any allowed
target is detected, only detected ones compete. When none is, the actor takes the one whose last
known position is the most recent, and never-seen targets come last. The order between two targets
that were never seen is not known.

A single target needs no score. With more, the highest sum wins, and the first in the list wins a
tie:

| Condition | Points |
| --- | --- |
| The actor has line of sight | +1000 |
| Current target, out of sight now, but in sight during the last 2 s | +1000 |
| In the actor's view cone, with line of sight | +100 |
| It is the current target | +100 |
| Both fight in melee, or both do not | +100 |
| Distance `d` in 3D | +1000 × (1 - min(d, 2048) / 2048) |
| Outside the actor's combat area | -2000 |
| In another place that is not loaded, for an actor that is not persistent | -2500 more |
| Dead | -500 |
| Fleeing | -500 |

- Sight and the view cone come from the actor's own detection record. One older than 2 s gives
  nothing.
- In another cell or worldspace, the current target counts as distance 0 and any other as 2048.
- The combat area is tested only when the actor's longest combat range is under 1024 units, or when
  the target is in another place.
- Melee means a one-handed or two-handed melee weapon or hand-to-hand in the right hand, or two
  empty hands. Bows, crossbows, staves, and spells are not melee.
- Being the player, damage, health, level, and strength give no points.
- A target that a dragon's rider orders beats the score until it leaves the list.

For example, the current target stands at 1024 units and has 1000 + 100 + 100 + 100 + 500 = 1800
points. A new one of the same kind at 256 units has 1000 + 100 + 100 + 875 = 2075. Both are in sight.
The actor changes its target at the next choice.

## Who an assisting actor fights

Each actor asks one question of each other actor near the player: would it help that actor? The
`GetShouldHelp` condition function asks the same question
(<https://ck.uesp.net/wiki/GetShouldHelp>). With A as the helper and B as the actor it helps, the
checks run in this order. Some of them ask the question again with another actor in A's or B's
place, and every check runs again for the new pair.

1. A always helps itself.
2. A commanded actor, such as a summon, is judged through its owner. When B has an owner, the
   answer is whether A helps that owner. Then, when A has an owner, the answer is whether that
   owner helps B.
3. The Morality filter, for a helper whose Morality is not "any crime". All three other values
   act the same. It stops A from helping a B that started its fight or committed a crime. When it
   stops A, a follower B is judged as the player instead; any other B gets no help.
4. A follower A helps the player, unless A would attack the player on sight for crimes. A
   follower A never helps a B in a fight against the player or against A. Otherwise it helps B
   when the player would help B, judged with the player's own Assistance and Morality.
5. A follower B counts as the player: A helps B when it would help the player.
6. A never helps a frenzied B, an actor whose Aggression is 3.
7. A helps B when its Assistance is "helps allies" and its reaction to B is ally, or when its
   Assistance is "helps friends and allies" and the reaction is ally or friend.

A follower is an actor in the player-teammate state. The check itself has no chance, no timer, no
detection, and no distance.

### Started the fight

An actor gets the mark of having started a fight when it starts fighting while it fights nobody:

- It attacks an actor that is not hostile to it and carries no mark itself. So a victim that
  fights back gets no mark, and two enemies that meet get none.
- It attacks the player while hostile to the player by its own Aggression and reaction. Fighting
  the player for the player's crimes gives no mark.
- It joins a fight on a side whose first fighter has the mark: it takes that fighter's mark.
- A script starts its fight, and it is not a guard.

The mark goes when that actor's fight ends. A helper still helps a marked B when the helper
already fights, or is hostile to, one of B's opponents.

### Committed a crime

B has committed a crime for the filter in two cases, and the hostility exception above does not
apply to them:

- B is the player, and the player resists arrest by the helper's crime faction. While that faction
  counts the player as an enemy, this holds for 300 seconds after the player resisted. Otherwise
  it holds while a guard fights the player.
- At least one guard responds to B's crime. At most 4 guards respond to one actor's crime. The
  count goes back to 0 when the crime alarm on B ends, such as at an arrest or a paid fine.

A would attack the player on sight for crimes when:

- A is a guard and the player's violent bounty with A's crime faction is above 2,999 gold, or the
  non-violent bounty is above its own line, which is off in the vanilla game.
- A is not a guard, and A's crime faction counts the player as an enemy, for 24 game hours after
  it began, or the crimes A knows the player committed are worth 100 gold or more.

A asks only while B is alive and in a fight, while both are loaded near the player, and while A
detects B. No distance is checked. A joins the fight on B's side and takes no target from B. It
then picks its own target from everyone B's side fights. So it turns against the player only when
the player is one of B's opponents, and only for that fight; no faction or relationship changes.

A does not join when it would also help one of B's opponents, or when it is hostile to anyone on
B's side.

A witness to an assault or a murder can help the victim against the attacker. That needs the
witness to help the victim and not help the attacker. When the attacker is the player, the
witness also stays angry with the player after the fight.

## Transient caps

The stuck-arrow limit is UESP's: "Only 15 missed arrows or bolts can be present at once"
([Archery](https://en.uesp.net/wiki/Skyrim:Archery)). Vanilla's
caps are in its code, and no open source states them.
