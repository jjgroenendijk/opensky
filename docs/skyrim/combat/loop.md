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
(<https://ck.uesp.net/wiki/Package_Flags>). It keeps its group, its target list, and its target, and
it goes on with its package ([Ignore Combat](groups.md#ignore-combat)).

## Allies

The CK wiki puts a summoned or reanimated actor "under the caster's control".

## NPC foes

The game checks detection every 1 to 2 seconds per actor
([detection](../ai/detection-schedule.md#who-runs-detection-in-the-game)). Each High-level actor
runs its own detection pass. The game waits 2.5 to 5 seconds in a
[complex scene](../ai/detection-schedule.md#complex-scenes). A loaded marker object makes a scene
complex, and not the number of actors.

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
   A script's [`StartCombat`](../scripting/papyrus-actor-natives.md#startcombat) is refused against
   a friend or an ally, unless one side is frenzied.

Being hostile alone puts nobody on the list. For example, a bandit is hostile to the player but has
not noticed the player. A guard attacks the bandit. The bandit fights the guard, and the player is
no target. Every member must [accept](groups.md#who-accepts-a-target) a new target, or the target is
refused. A new
fight with the player is also refused when the player's own list already has 20 targets
([how a group starts](groups.md#how-a-group-starts)).

A teammate of the player never starts a fight on sight, so way 1 does not start one for it
([followers](groups.md#followers)).

A new record starts unseen, with 99 stealth points. The game asks the group's High-level members
for a detection check of it at once.

A hit adds the attacker while the hit is processed, and starts combat for a victim that was not
fighting. The attacker is not added when the victim is dead or is the attacker itself, when the
weapon has the Non-hostile flag, or when the attacker is a friend or an ally of the victim and is
not Frenzied. A victim that already fights somebody else also refuses an attacker that a member of
its group does not [accept](groups.md#who-accepts-a-target). A neutral NPC whose blow goes astray
is such an attacker, as long as the victim is not on its own list. A swing or an arrow that misses
adds nobody. The player's blows on friends and allies go through the [friendly
fire](../ai/hostility.md#friendly-fire) count first.

An actor that starts combat with another one, without a hit, puts only that one on its own list. The
other is not alerted, and adds the attacker by one of the four ways.

A target on the list is not tested again for hostility, so two neutral NPCs that a script sends
against each other fight on. A target leaves the list by the rules of
[keeping a combat target](../ai/detection.md#keeping-a-combat-target).

A dead target stays on the list until the group's next check, about one second. Some events take an
actor off a list [at once](detection-dialogue.md#removals-without-the-check).

## Whom a blow may harm

An NPC in combat does no damage with a [melee blow](melee.md#targets), a bash, or an arrow to an
actor that is not on the target list of its group. Such a melee blow puts nobody on a list and
reflects nothing. An NPC that is not in combat, and the player, may harm anybody. The player's
arrows and explosions spare only a ridden dragon.

| An NPC in combat, victim not on its group's list | Result |
| --- | --- |
| Melee blow, bash, or arrow | No damage, also when its package has the "Ignore Combat" flag |
| Blow of its explosion | No damage, unless its package has the "Ignore Combat" flag |
| Hostile effect of a spell, an enchantment, or a poison | None, unless its package has the "Ignore Combat" flag |

The enchantment and the poison come before the blow. A ghost takes neither blow nor hostile effect.
An NPC's explosion never strikes that NPC, but the player's own can strike the player.

Example: a guard swings at a bandit and the blade also meets a farmer. The farmer loses nothing,
because the guard's group has only the bandit on its list.

## Which target an actor chooses

An actor chooses again more than 1 second after a choice that kept its target, and more than 3
seconds after one that changed it. Every choice starts the time again. It chooses at once when it
has no target, or when its target is dead, unconscious, disabled, deleted, or off the list. A hit, a
new target on the list, losing sight of the target, and a target that starts to flee do not make it
choose. When no target can be chosen, the actor has no target, and its own combat ends at its next
update, after a running swing or bash has finished. The group keeps a target that this actor may not
choose while other members remain.

Two kinds of targets are not allowed:

- a target in another encounter zone, unless the actor's zone has the "Disable Combat Boundary"
  flag. The zone is the one of the cell where each actor stands now, and not of its start place. A
  cell without a zone uses the zone of its worldspace. All places without a zone count as one zone.
  An INI setting can turn this rule off, and the rule is on by default;
- a child, when the actor is a teammate of the player. The script function `SetPlayerTeammate` sets
  this state, and the condition `GetPlayerTeammate` reads it. A summon does not get it, and being
  commanded is not tested. So a summon can choose a hostile child, and a follower cannot.

A target counts as detected when the group's best value for it is above 0, its stealth points are 0,
and it is not lost. The current target also counts while it is still noticed. When any allowed
target is detected, only detected ones compete. When none is, the actor takes the one whose last
known position is the most recent, and never-seen targets come last. Two never-seen targets are
compared by the time their last known position was set: the newest wins. With equal times, the first
in the list wins.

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
| Outside the actor's [combat area](combat-area.md) | -2000 |
| In another place that is not loaded, for an actor that is not persistent | -2500 more |
| Dead | -500 |
| Fleeing | -500 |

- Sight and the view cone come from the actor's own detection record. One older than 2 s gives
  nothing.
- In another cell or worldspace, the current target counts as distance 0 and any other as 2048.
- The combat area is tested only when the actor's longest combat range is under 1024 units, or when
  the target is in another place. This range is the one of the best usable attack item at that
  moment, and not the longest of all items. The [combat area](combat-area.md) page gives the centre
  and the size of the area, and what an actor outside it does.
- Melee means a one-handed or two-handed melee weapon or hand-to-hand in the right hand, or two
  empty hands. Bows, crossbows, staves, and spells are not melee.
- Being the player, damage, health, level, and strength give no points.
- A target that a dragon's rider orders beats the score until it leaves the list.

For example, the current target stands at 1024 units and has 1000 + 100 + 100 + 100 + 500 = 1800
points. A new one of the same kind at 256 units has 1000 + 100 + 100 + 875 = 2075. Both are in
sight. The actor changes its target at the next choice.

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
detection, and no distance. The three ways in which a follower and the player come together in one
fight are in [followers](groups.md#followers).

### Started the fight

An actor gets the mark of having started a fight when it starts fighting while it fights nobody:

- It attacks an actor that is not hostile to it and carries no mark itself. So a victim that
  fights back gets no mark, and two enemies that meet get none.
- It attacks the player while hostile to the player by its own Aggression and reaction. Fighting
  the player for the player's crimes gives no mark.
- It joins a fight on a side whose first fighter has the mark: it takes that fighter's mark.

A fight that a script starts follows the same rules. A guard that a script sends against the player
also makes its crime faction count the player as an enemy for 24 game hours.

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

## How many fight the player

With 20 actors in a fight with the player, another NPC that tries to start one is refused. It goes on
with what it did and can try again later. No limit is known for fights between NPCs.

## Transient caps

The stuck-arrow limit is UESP's: "Only 15 missed arrows or bolts can be present at once"
([Archery](https://en.uesp.net/wiki/Skyrim:Archery)). Vanilla's
caps are in its code, and no open source states them.
