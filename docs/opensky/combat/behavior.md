---
type: Subsystem
title: Combat behavior
description: The per-actor combat machine - its phases, how it chooses between a swing and a spell, its settings and why each was chosen, blocking, fleeing, searching and giving up, hit reactions in both directions, reaction clips, and its cost per step.
tags: [engine, combat, combat-ai, npc, magic]
---

# Combat behavior

The game's combat facts are on [the Skyrim page](../../skyrim/combat/behavior.md).

Each engaged actor runs one combat machine. It decides when to swing, block, cast, run, and search.
Who fights at all is on the [combat loop](loop.md) page.

The machine does not own a damage path. The blow, the block, the stagger, the death, and the ragdoll
go through the same code the player's fight uses ([melee damage](melee-damage.md)). The
machine only decides who swings, when, and from where.

## Phases

The machine is a pure value, moved one fixed step at a time. So a run at 60 frames per second and a
run at 144 give the same fight. Each actor has its own machine.

| Phase | Leaves when | Asks the world for |
| --- | --- | --- |
| `idle` | It perceives the target, or a script or a blow puts it in the fight | Nothing |
| `approaching` | It is inside its own weapon reach, minus the slack | A path to the target |
| `spacing` | The attack interval is over | A stop |
| `blocking` | The block time is over | A stop |
| `casting` | The spell's charge time is over, plus the hold for a held spell | A stop, and a cast started and released |
| `windup` | The first hit frame, or without a graph the windup time | Nothing |
| `contact` | One step | Nothing. Without a graph the hit volume runs here, once |
| `recovery` | The combo window opens or the graph ends the attack; without a graph the recovery time | Nothing |
| `staggered` | The stagger time is over | Nothing |
| `fleeing` | It is further from the target than the break distance | A path away from the target |
| `searching` | It sees the target again, or the search time is over | A path to the remembered position |
| `disengaged` | It sees the target again | A stop, and a new package choice |

When the actor's graph takes the start event, the graph times the swing: each `HitFrame` it fires
lands one blow ([hit frames](../../skyrim/combat/hit-frames.md)). A swing whose graph fires no mark
ends after 10 s. An actor without a running graph uses the timers below.

The attack phases match the player's own melee phases on purpose, so both sides of a fight can be
read against each other. A stagger takes the attack away, as the graph's stagger transition does for
the player. The graph also decides when an attack may start
([actor graphs](../../skyrim/animation/actor-graphs.md#when-an-attack-may-start)).

The machine asks for movement and never moves anything. Its command goes to the navigation mover,
which owns the capsule, the navmesh path, stuck recovery, and saving
([navigation](../ai/navigation.md)). A combat layer that wrote positions would be a second source of
movement that disagreed with the first. So fleeing is "ask for a point away from the target", not
"walk backwards". A point no navmesh reaches is a refused request the machine tries again, not a
slide through a wall.

The block roll and the flee angle are random. They come from a generator seeded per actor from its
`ReferenceKey`, the same splitmix generator `GetRandomPercent` uses. The seed is built from the
key's own text, not from `hashValue`: Swift seeds `String` hashing per process, so a `hashValue`
seed would make two runs of the same fight differ.

## Swing or spell

Casting is a phase, not a kind of attack. A swing lands at its hit frames, or without a graph at the
contact step. A cast is timed by the `SPIT` charge time and lands wherever its delivery takes it
([magic](../magic/active-effects.md)). They share only when they are chosen:

- An actor that cannot reach its target with a weapon casts with probability `rangedCastChance`
  when it can afford a spell that reaches. The roll is made once per approach, not once per step.
  At the base value of 1 it always casts, because it would otherwise walk toward someone while
  holding something it could have thrown. A style that prefers weapons lowers it.
- An actor inside weapon reach casts with probability `castChance`, and swings otherwise, from the
  same seeded generator as the block roll.
- The spell is the most expensive one it can both afford and reach with. Ties go by spell order.
  Cost as a measure of strength is a choice: no record says how a caster ranks its spells. This
  spends a full bar on the strongest spell and falls down the list as the bar drains.
- A caster that can afford nothing goes back to closing in and swinging, so a mage out of magicka
  stays in the fight.

A charge is dropped in exactly one place: the step that left the casting phase without releasing.
So fleeing, losing the target, giving up, a stagger, and death all clean up a cast none of them
started.

## Combos

With a graph, the next attack may start once the graph opens its combo window, and the ordinary
attack roll decides whether it does. The rest of this section is for an actor without a graph.

A one-handed swing can chain into the next, as the player's combo does
([melee combat](melee.md#combos)). At the contact step of a sword, dagger, axe, or
mace swing, the actor rolls `comboChance` with its seeded generator. On a hit, the next swing starts
halfway through the recovery, inside the combo window, instead of after the attack interval. While
it waits, `GetAttackState` reads 4 (next attack). A chain holds at most `maximumComboSwings` swings.
A target that stepped out of striking distance ends the chain, and the actor goes to spacing. A
two-handed weapon, a bow, or bare hands never chains.

Both values here are OpenSky's.

## Settings

Every value here is OpenSky's. So they are chosen in the open, with a reason each. An actor's
[combat style](#combat-style) then scales some of them.

| Setting | Value | Why this value |
| --- | --- | --- |
| Attack interval | 1.6 s | Slow enough to block, draw a bow, and see what happened between blows. Only an archer waits it; a melee actor rolls its [attack chance](../../skyrim/formats/combat-style.md#attack-and-bash-chances) |
| Windup, without a graph | 0.45 s | About where the vanilla one-handed attack clip puts its `HitFrame` |
| Recovery, without a graph | 0.35 s | Follow-through with no new attack |
| Stagger | 0.7 s | How long a hit holds the attack away when the actor's graph does not play the stagger ([hit reactions](hit-reactions.md#the-stagger-mark)) |
| Block chance | 0.35 | About one gap in three: often enough to learn, rare enough that attacks still end fights |
| Block time | 1.6 s | Equal to the interval, so blocking replaces the wait without changing the rhythm |
| Reach slack | 24 units | More than the mover's 12-unit waypoint tolerance, so a target at the edge of reach does not cause back and forth |
| Command interval | 0.5 s | Sixteen path queries a second at the engagement limit, inside the navigation budget |
| Flee health | 0.2 of maximum | Visible before the kill, not set off by the first blow |
| Flee distance | from the install | See [game settings](#game-settings) |
| Flee break distance | flee distance + 400 units | More than one flee hop, so a path the navmesh cut short is tried again |
| Search time | 30 s | The time after which the game drops a lost target ([detection](../ai/detection.md#keeping-a-combat-target)) |
| Cast chance | 0.5 | Even odds in weapon reach. A caster that never swings is pinned by an opponent who closes in. One that always swings never looks like a mage |
| Ranged cast chance | 1 | Out of weapon reach a caster with a spell to throw throws it |
| Held spell time | 1.5 s | Two applications of a once-a-second effect: long enough to see a beam, short enough to decide again |
| Combo chance | 0.3 | A chain about one swing in three: often enough to see, rare enough that a block still answers most swings |
| Most swings in a combo | 3 | The vanilla one-handed attack chain has three swings |

An actor without a shield blocks at the chance times `fCombatBlockChanceWeaponMult` (0.25 in the
install). The shield is checked when the actor's machine is made.

## Combat style

An actor's `CSTY` [combat style](combat-style.md) scales the settings above for that
actor. No source says how the game turns a style multiplier into behavior, so each mapping is
OpenSky's. Each one is monotonic, is clamped, and leaves the settings unchanged at 0.5, the
middle of the 0 to 1 range that vanilla styles use. Vanilla `DefaultCombatstyle` sets both
multipliers to 0.24, so an actor on it attacks less often and blocks less than the base.

| Setting | Scaled by | Rule | Clamp |
| --- | --- | --- | --- |
| Attack chance | Offensive multiplier | `lerp(offensive, 0.05, 1)`, rolled every 0.25 s in reach, as the game does | None |
| Attack interval | Offensive multiplier | Base times 0.5 / offensive: twice the offense, half the wait. An archer's wait | 0.5 to 2 times the base |
| Block time | Offensive multiplier | The same scale as the attack interval, so a block still replaces one gap | 0.5 to 2 times the base |
| Block chance | Defensive multiplier | Base times defensive / 0.5 | 0 to 0.9 |
| Cast chance | Melee and magic equipment score multipliers | Base times 2 times magic / (magic + melee); equal scores give the base | 0 to 0.9 |
| Ranged cast chance | Melee and magic equipment score multipliers | 2 times magic / (magic + melee); equal scores and a magic-leaning style keep 1 | 0 to 1 |

So two bandits with the same spell fight differently: one on a melee style (magic score below
melee) mostly closes in and swings, and one on a magic style stands off and casts.

The in-reach chances never reach 1, so the other choice stays possible. A member a record leaves
out, or a value that is not finite or not positive, counts as the neutral value. An actor with no
style of its own has the [default style](combat-style.md#actors).

## Blocking

The block query answers for everyone. The player's comes from the melee runtime's graph state. Every
other actor's comes from its machine's `blocking` phase. A blocked hit in either direction uses the
same damage formula.

Every actor runs the game's block loop: block attack, offensive bash, and block on every pass, a
0.25 s wait when none passes, and bashes from a held guard ([combat blocking](blocking.md)).

## Game settings

Each use of a setting is OpenSky's reading.

| Setting | OpenSky's use |
| --- | --- |
| `fConfidenceCautious` | A cautious actor breaks off below this strength |
| `fConfidenceAverage` | The same for average |
| `fConfidenceBrave` | The same for brave |
| `fCombatConfidenceModifierMin`, `...Max` | The range of the per-actor confidence nudge |
| `fFleeDistanceInterior` | How far a fleeing actor runs indoors |
| `fFleeDistanceExterior` | The same outdoors |
| `fCombatDistance` | The base spacing the follow radius scales |
| `fCombatFollowRadiusMult` | An NPC's ally farther than spacing times this walks back |
| `fCombatTeammateFollowRadiusMult` | The same for the player's allies |
| `fCombatAdvanceOuterRadius...` | An approach runs beyond this; note 1 |
| `fCombatAdvanceInnerRadius...` | A caster backs off to this first; note 1 |
| `fCombatCurrentWeaponAbsoluteMaxRangeMult` | Striking distance times this keeps a fighter waiting |
| `fCombatAbsoluteMaxRangeMult` | Past striking distance times this, a closer casts |
| `fAIUseWeaponDistance` | No spell or shout at a target farther than this |
| `iAICombatRestoreHealthPercentage` | Below this health share an actor heals itself |
| `fAIShoutMinAimSeconds` | A shout aims at least this long |
| `fAIShoutToleranceDegrees` | A shout needs the target inside this angle |
| `fAIShoutRetryDelaySeconds` | A shout that missed its aim waits this long |
| `fCombatOrbitDistance` | How far a flying actor circles from its target |
| `fCombatHoverTimeMin` | The shortest air stage of a flying actor |
| `fCombatPerchAttackTimeMin` | The shortest perch stage |
| `fCombatGroundAttackTimeMin`, `...Max` | The ground stage, by the style's ground time |

Note 1: [combat approach](approach.md) gives the game's rule for both radii and
for the speed in each band. A caster's back-off lasts at most 2 s, which is OpenSky's own number.

The advance, range, healing, shout, and flight settings reach the fights that start while the
switch "Game combat settings" is on. Off keeps OpenSky's own numbers, for the older tests.

Healing: a spell counts as a heal when it is a hand-cast spell aimed at the caster, carries no
hostile effect, and one of its effects is a value modifier on Health that is not detrimental, such
as Healing. The costliest heal the actor can pay for wins.

Shouts: a shout on the NPC's own or race spell list (`SPLO` entries that name a `SHOU`) goes off
as its strongest word. The actor stands, turns to its target, and lets go once the aim time has
passed and it faces the target within the tolerance. Facing away for twice the aim time drops the
shout. After a shout the actor waits the word's recovery time; an NPC has no Shout Recovery Mult.
A shout needs no magicka and no hand, and comes before a spell or a swing.

## Flying combat

An actor whose race flies fights
in three stages: in the air, on a perch, and on the ground. A fight starts in the air.

- Air: the actor circles its target at the orbit distance and casts from range, but does not
  swing. It lasts `fCombatHoverTimeMin` times the style's hover time over its 0.5 default, never
  less than the minimum.
- Perch: after an air stage, with the style's perch attack chance, the actor stops and casts from
  where it stands. It lasts like the air stage, from `fCombatPerchAttackTimeMin` and the style's
  perch attack time.
- Ground: otherwise the actor lands and fights as any actor does, for a time between the two
  ground settings by the style's ground attack time (`CSFL`,
  [combat style](combat-style.md)).

After a perch or ground stage the actor goes back to the air. The stages pick where the actor
flies: [dragon flight](../world/dragon-flight.md) takes off, circles, hovers, and lands it. The
stage order and the time mapping are OpenSky's reading.

## Fleeing

When its Confidence breaks it off (see Confidence and Assistance), or without one at or below
the flee health fraction, an actor stops fighting and runs. It asks for a point at the flee
distance along the line from the target through itself, turned by a seeded angle. So a straight
line into whatever is behind it is not the only try, and two actors fleeing one swing scatter. It
asks again each command interval until it is past the break distance, and then leaves the fight.

A fleeing actor is still engaged, so the combat music plays while it runs and stops when it is away.
Health rising above the threshold does not bring it back: nothing heals an NPC mid-fight, and an
actor that ran and then turned around again would be hard to read. An actor still under the
threshold does not start a fight at all, so the one it fled from does not restart the moment it
looks back.

## Confidence and Assistance

OpenSky reads both as actor values, 1 and 5, so a script that sets them is followed. Each
actor's values start from its AI data, through the template's Use AI Data flag. An actor with
no AI data starts as average, which is 2.

For the levels between, the numbers are OpenSky's.
The actor compares its strength with its target's:

- strength = own health fraction / target health fraction × √(level ratio)
- the level ratio is clamped to 0.5 through 2, so a low-level wolf at full health still fights
- it breaks off below the `fConfidence*` strength of its level: cautious 0.375, average 0.15,
  brave 0.0375 ([game settings](#game-settings))
- the modifier is fixed per actor in the range of `fCombatConfidenceModifierMin` and `...Max`,
  so a crowd of one record does not run at one moment. A nudged confidence between two levels
  blends their strengths

An actor whose Confidence breaks it off starts the fight and flees on the next step. Only an actor
with Aggression 0 and Confidence 0 flees at once and starts no fight: when its aggro radius would
make another actor attack, or when its race has the "non-hostile" flag. Without actor values, the
flee health fraction below is the rule.

Assistance: a calm living actor within 2,048 units of an engaged one joins
the fight on that actor's side when it helps it. The radius is
OpenSky's. Against an NPC the helper fights that NPC and stays calm toward
the player ([NPC foes](loop.md#npc-foes)).

The launcher's graphics page has a saved switch, Confidence and Assistance. Off gives the flat
health rule and lone fighters.

## Aggro radius

An actor that is not hostile warns a stranger near it and may attack it. The rule is on the
[aggro radius](../ai/aggro-radius.md) page.

## Searching and giving up

When [detection](../ai/detection.md) stops reporting `detected`, the actor goes to the position
detection remembered and looks around for the search time. Detection drops that position as soon as
the level decays to nothing, so a stale position is never walked to.

- While searching, `GetCombatState` returns 2 ([conditions](../scripting/condition-records.md)).
- A searching actor is still engaged, so the player is still in combat.
- Seeing the target again resumes the chase.
- When the search time ends, the actor stops and its package is chosen again at once.
- Losing the target with nothing remembered gives up at once, instead of searching where the actor
  stands.

Giving up leaves hostility as it is. The package is a fresh choice, not a resumed one: the world
moved on during the fight, and the package the schedule names now is the right one.

## Hit reactions

- The target staggers. A landed player hit interrupts that actor's machine and plays the stagger
  clip. An actor that was not fighting joins the fight: being struck tells it where someone is. The
  hit also raises `staggerStart` on the target's behaviour graph. An NPC with no running graph
  answers false, and the trace records that.
- The player recoils. A landed opponent blow writes `recoilMagnitude` and then raises `recoilStart`
  on the player's graph, in that order, so the recoil reads this blow's number. The melee runtime
  uses the same write-then-raise order for a stagger.

The HUD damage flash is a value, not a drawn effect: 1 on the step a blow lands, falling to 0 over
0.35 s. That time is OpenSky's.

## Attack events in the game

Which graph event an NPC's attack sends, and how the player's attack action becomes one, is on
[attack data](../../skyrim/combat/attack-data.md#attack-events-in-the-game).

## Reaction clips

An NPC plays one clip at a time. It can take a short override clip and go back to idle when it ends.

| Reaction | Clip |
| --- | --- |
| Attack | `meshes\actors\character\animations\h2h_attackright.hkx` |
| Stagger | `meshes\actors\character\animations\1hm_staggerbacksmall.hkx` |
| Hit reaction | `meshes\actors\character\animations\h2h_recoilright.hkx` |

So an unarmed actor plays the one-handed small stagger. All of them use the same character rig, so
the clip binds. It is a substitution, written down here.

## Cost

The budget is 0.1 ms per fixed step. The loop runs beside physics, animation, and the Papyrus VM on
the same step, and a tenth of a millisecond leaves the frame to the systems that draw. With 32
actors in loaded cells, more than a room holds, one step measures about a third of that. The
engagement limit keeps the cost flat as a room fills: 32 hostile actors give 8 machines, and the
other 24 are counted and skipped.
