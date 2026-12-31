---
type: Game Behaviour
title: Shouts
description: How the player's shout key, the behaviour graph, and the shout records work together; how words are learned and unlocked with dragon souls; and how the cooldown is timed.
tags: [engine, magic, shouts, behaviour-graph, perks]
---

# Shouts

A shout (`SHOU`) has up to three words of power (`WOOP`). Each word has its own spell and its
own recovery time ([shout records](../formats/shouts-equip-slots.md)). The player shouts with the
shout key: a tap shouts the first word, and a longer hold shouts more of the unlocked words.

## Sources

- UESP "Skyrim:Dragon Shouts" (<https://en.uesp.net/wiki/Skyrim:Dragon_Shouts>): "Tapping the
  shout button will unleash the weakest version of the shout, holding it down briefly will release
  the middle version, and simply holding the button will unleash the most powerful available
  version of the shout. Once the shout is fully charged, your character will release it
  automatically."
- UESP "Skyrim:Fortify Shouts" (<https://en.uesp.net/wiki/Skyrim:Fortify_Shouts>): a magnitude of
  0.2 "reduces the `ShoutRecoveryMult` actor value from its base value of 1.0 to 0.8".
- The install's `0_master.hkx` and `shout_behavior.hkx`, the `AllowShoutingPerk` record, the
  `fShoutTime1` and `fShoutTime2` settings, and the `Shout` row of `controlmap.txt`. All were read
  from the install.

## What the player knows

- A shout is known when `Actor.AddShout` gave it, or when one of its words is known.
- Words unlock in order. The shout can use the words from the first one up to the first locked
  word.
- Unlocking a learned word spends one `Dragon Souls`, the same actor value the Dragonborn altar
  spends.

The Shouts section also shows how fast the world and the player run while a Slow Time effect is
on the player ([Slow Time](archetypes.md#world)).

## Magic menu

The magic menu lists each known shout under `sShouts`, and in the first tab, by name. The
equipped shout is marked. Accept equips the selected shout. While a shout is under way the
equip is refused with `sFailShouting` ("You cannot change shouts while shouting.").

The left-hand key unlocks the next learned word of the selected shout. With a dragon soul it
asks `sConfirmSpendSoul` ("Spend Soul?") with Yes and No, and Yes spends one. With none, the HUD
shows `sFailSpendSoul` ("Dragon Souls are required to unlock shouts."). A shout with no learned
word left to unlock takes the key as an equip. The game binds unlocking to its own key; which
key is not confirmed.

## One shout, step by step

1. The key goes down. The shout is refused when Mod Shout OK (entry point 82) is not above 0, when
   the cooldown runs, when no shout is equipped or none of its words is unlocked, or when a hand
   casts. Entry point 82 starts from 0; `AllowShoutingPerk` adds 1 once its quest stage is done.
2. While the player inhales, the game writes `bWantCastVoice` true. `0_master.hkx` turns the
   rise into `BeginCastVoice` with a `BSEventOnFalseToTrueModifier`, and the graph plays the
   inhale.
3. The key comes up, or the hold reaches its end: 0.2 s with one unlocked word, 0.9 s with more. The
   game performs [`ActionVoiceRelease`](#voice-actions), and the graph plays the exhale.
4. The exhale clip raises `Voice_SpellFire_Event` (two clips spell it `Voice_Spellfire_Event`).
   The spell of the shouted word fires on that frame, at full power and with no magicka cost.
5. The cooldown is the word's recovery time times `Shout Recovery Mult`, whose base is 1.

The hold picks the words, counted from the request. At `fShoutTime1` (0.2 s) with the key still
down, the shout takes the highest unlocked word: with one word it fires there, with more the player
says `VoicePowerStartLong`. At `fShoutTime2` (0.9 s) with the key down, it takes the highest word
again and fires it. `GetCurrentShoutVariation` answers the word taken so far, 0 to 2, and -1 with no
shout ([the rule](../scripting/condition-functions-states.md#shouts-and-hand-items)). A key let go
before 0.2 s gives one word, and one let go between 0.2 s and 0.9 s gives two. The player speaks the
same voice power lines as an NPC ([An NPC shout](#an-npc-shout)): with a long shout the second line
comes at the release.

## An NPC shout

The Shout package procedure (<https://ck.uesp.net/wiki/Shout_(Procedure)>) has five parameters:

| # | Type | Name | Use |
| --- | --- | --- | --- |
| 0 | Single reference | Location | Where to stand before the shout. Built when the procedure starts; one that cannot be built fails the procedure |
| 1 | Target selector | Shout | A specific `SHOU`, or the shout type (0x1C). Kinds 5 and 6 name nothing |
| 2 | Single reference | Target | What to shout at: any reference, actor or not. Kind 6 is the shouter itself; kinds 1 and 2 never resolve |
| 3 | Bool | Hold When Blocked | Missing means false |
| 4 | Bool | Just Headtrack | Missing means false |

The shout type takes the first shout in the actor base's `NPC_` spell list that is a `SHOU`.
A specific shout is cast whether or not the actor knows it: the spell list is read only for the
shout type. Each update the procedure puts the shout in the actor's voice slot, which sends the
unequip and equip events. The selector decides what happens when no shout comes out of it:

| Shout selector | Result |
| --- | --- |
| None, or a selector kind of 3 or 4 | The procedure fails |
| A specific form that is not a `SHOU`, or a selector kind of 5 or 6 | Waits for ever, with no shout |
| A type other than the shout type, or no shout in the spell list | Tries again each update, with no shout |

`dunCGAlduinPerchShoutTemplate` names `DragonFireBreathShout01`, with Just Headtrack on. Its own
target is the linked reference, and its Location is the shouter.

### The target

The target can be any reference. A marker is a valid target. There is no range test: a target
far away is still shouted at. The CK wiki's "if the target is within range" is the Location:
without Just Headtrack the actor first travels there.

| Target | The point it is aimed at |
| --- | --- |
| An actor | Its head: the race's head body-part node, else its position plus 0.85 times its height, times 0.57 while it crouches |
| Any other reference | Its position plus the centre of its bound box, not turned or scaled. The box is the loaded 3D's box, else the base's `OBND` |

A head that tracks a reference that is not an actor looks at the reference's own position.

A target that resolves to nothing, such as an empty alias, a deleted reference, or a target of
kind 1 or 2 ([package target kinds](../formats/packages.md#procedure-tree)), is looked for
again on each update, with no time limit. Until one resolves the actor does nothing: it does
not turn, does not aim, and keeps its old head-track target. A target that resolves is kept while
it stays valid.

The actor turns, aims, and head-tracks only when it and the target are in the same interior
cell, or the same worldspace, as the Location. Otherwise the shout still starts, with no turn
and no head-track. Only an actor with full AI shouts; one on a lower AI level only travels to
the Location.

At Helgen, `MQ101AlduinAttackScene1` gives Alduin `dunCGAlduinShoutTower01` while he sits on the
tower. Its Location is the actor itself, its Shout is `dunCGDragonStormCallShout` (`000B2387`),
and its Target is the marker `MQ101AlduinTowerAttackTargetREF` (`000A700C`, base `XMarker`).
`XMarker`'s `OBND` runs from (−18, −20, 0) to (18, 18, 16), so the aim point is the marker
plus (0, −1, 8). The scene's phase waits until this package is done, so a shout that never
fires holds the whole opening at stage 130.

| Package on the towers | Shout | Target |
| --- | --- | --- |
| `dunCGAlduinShoutTower01` (`000B2DC6`) | `dunCGDragonStormCallShout` | `000A700C` |
| `dunCGAlduinShoutTower02` (`000B2DC7`) | `MQ101DragonUnrelentingForceShout` | `000A700C` |
| `dunCGAlduinCShoutWhilePerchedPkg` (`000E1E9A`) | `DragonFireBreathShout01` | `000D56A7` |
| `dunCGAlduinAShoutWhilePerchedPkg` (`00108B55`) | `DragonFireBreathShout01` | Itself |

Each update the actor looks at the target and equips the shout. It is ready when:

- without Just Headtrack, the actor turns its body and [faces the
  target](#facing-the-target-of-a-shout-package);
- with Just Headtrack, the body does not turn and the actor does not go to the location; the head
  turns to the target, and the actor is ready at once, wherever the head points;
- without Just Headtrack, a sitting or sleeping actor first gets up, and does nothing else on
  that update, before it travels or turns. With Just Headtrack it stays seated;
- with Hold When Blocked, no other actor blocks the shout. An actor blocks when it is nearer to
  the shouter than the target, by straight 3D distance, and the yaw to it is within 10° of the
  shouter's own body heading. Pitch does not count. The shouter, the target, disabled actors, and
  dead or downed ones never block; allies and neutrals do. While blocked, the procedure waits and
  tests again on each update. A shouter that targets itself is never blocked, because no actor
  is nearer than a distance of 0.

A target of kind 6 is the shouter itself. With Just Headtrack it resolves at once and the actor is
ready at once on each update. The head tracks nothing, because a look target that is the actor
itself [turns graph head tracking off](../animation/head-tracking.md#what-an-actor-looks-at), and
the cast's target is the shouter. `dunCGAlduinAShoutWhilePerchedPkg` works this way: Alduin
breathes fire from the perch along his casting node, as [his clip](#a-breath-from-a-perch) turns
it.

#### Facing the target of a Shout package

Without Just Headtrack, the test depends on the weapon in the right hand:

| Right hand | Angles | Limit |
| --- | --- | --- |
| Bow, crossbow, or staff | Yaw and pitch, from the `Weapon` node to the target's aim point, or from the feet without that node | Half of `fAIShoutToleranceDegrees` (5°) each, so 2.5° |
| Anything else, or nothing | Yaw only, from the actor's position to the target's position | 35°, or 70° when the target is a dead actor |

The 35° and 70° are built in. The yaw is measured from the heading of the body, and the pitch from
its pitch. A failed test keeps the actor waiting and turning, without a time limit. Example: a
target 20° to the side is ready for an actor with a sword, but not for one with a bow.

The package asks for the turn on each update until the step ends, also after the shout has started.
Losing the angle then does not stop the shout. The yaw turns with the actor's normal limits and ends
within 1°. The pitch goes all the way in one update. It is measured from 0.75 times the actor's
height above its feet and held to 90° up and down; the pitch of a flying actor goes to 0. The weapon
is not drawn. While a graph sets `bAimActive`, the pitch and the yaw correction come from the
graph's own aim.

#### Casting

Once ready, and when the voice is free, the actor casts the shout with the target as the
cast's target. What the target does depends on the spell's delivery:

| Delivery | Where the spell goes |
| --- | --- |
| Self | On the caster; the target, the facing, and the aim do not matter. Helgen's `dunCGDragonVoiceStormCall` (`000B2388`, every word, recovery 60 s) is one |
| Aimed | From the casting node, or the position plus 0.7 times the actor's height without one, straight at the target's aim point, leading for its velocity by the projectile's speed. A race with `aimsFromMagicNode` aims along the node instead, below. Body and head facing do not change it. The player, or an actor the player controls, uses its own heading and pitch |
| Target actor | The target reference itself |
| Target location | Starts at the casting node, snapped to the navmesh when the effect asks |

When the voice is already busy at that moment, the procedure stops that cast and ends without a
shout. A refused start is tried again on the next update. The procedure then waits for the spell
to fire and the voice to be free, and is done. A scene that runs a Sit and then a Shout package
waits until the actor sits fully on the asked seat.

A retry clock starts at 0 with the request. Above `fAIShoutRetryDelaySeconds` (4 s, a built-in value
no plugin sets) without the spell firing, the procedure starts again from its first step:

- While the voice is busy, the clock rises only with Just Headtrack and a head node, and stops at
  `fAIShoutMinAimSeconds` (2 s).
- While the voice is free, the clock rises.

So the wait after a lost shout is 4 s minus the busy time, which counts for at most 2 s. Example: a
shout with Just Headtrack hangs for 3 s and is lost. The next try comes 2 s later. Without Just
Headtrack it comes 4 s later.

The cast start itself does not test if the actor sits. A dragon's graph sends `BeginCastVoice` only
while `bWantCastVoice` is true and `IsShouting` and `IsBusy` are false.

A race with flag 0x00010000 in `RACE DATA`, `aimsFromMagicNode`, aims a spell along its casting
node's own heading and pitch when that node exists. Both come from the node's Y axis: its flat
direction, and its angle above or below the horizon, at most 89°. The roll is dropped. Nothing is
added, neither the actor's pitch nor a tilt-up angle. The target is not used and there is no lead.
`DragonRace` has the flag, and a voice casts from `NPC Head MagicNode [Hmag]`, so a dragon's
breath goes where that node points, which is not the direction of the skull. A concentration
spell, such as `VoiceDragonFire01` (cast time 2.4 s), launches again on the projectile's interval.
On each frame the projectile moves to the casting node and turns with the node for a flagged race,
and else with the actor's aim heading and pitch. The target is not read again.

The breath of a concentration shout runs like this:

1. The spell fires with a breath time of 0, and the recovery starts.
2. The projectile launches again on its interval while the breath time rises.
3. When the breath time passes the spell's cast time, the game breaks off the cast. A cast time of 0
   sets no limit. The graph event `InterruptCast` breaks it off earlier. The flame is removed at
   once ([flame spells](flame-spells.md)).
4. `ActionVoiceInterrupt` makes the dragon's graph play `shoutStop`, which sets `IsShouting` to
   false. The voice is then free, and the Shout package is done.

Example: `VoiceDragonFire01` breathes for 2.4 s. An NPC shouts three words, so the fire starts at
least 0.9 s after the request, and the 8 s limit below counts from the request too.

### A breath from a perch

The dragon's graph has one look-at part. It turns `NPC Neck1` to `NPC Neck5` by at most 180° each,
`NPC Head` by at most 45°, and `NPC Head MagicNode [Hmag]` by at most 10°. So where it is on, it
also bends the fire toward the target. The perch state switches it by `bCanLookAtTarget`:

| Perch state | Look-at |
| --- | --- |
| Tower hole: idle, bite, and shout | Off |
| Tower, word wall, and rock: idle and shout | On, within 120°. Past the limit the head still turns as far as it can |
| Roar and stagger on these perches, and the lake perch | Off |

The graph has no aim variables. So on the tower hole only the clips move the neck, the head, and
the casting node. The breath clip `Special_AlduinTowerExhale.hkx` turns the casting node against
the skull, from +6° to about −45° in its first 0.17 s, and holds it there until about 2.7 s. In
the table the heading counts from the dragon's own, positive to the right:

| Clip time | Fire heading | Fire pitch | Skull pitch |
| --- | --- | --- | --- |
| 0.33 s, the fire starts | −4° | 37° down | 7° up |
| 1.0 s | −6° | 35° down | 8° up |
| 1.5 s | +8° | 34° down | 6° up |
| 2.0 s | +9° | 32° down | 8° up |
| 2.67 s | −24° | 39° down | 8° down |

An NPC always shouts the highest word slot, from 3 down to 1, that has both a word and a spell.
No NPC path checks which words are unlocked, and the procedure has no word count.

The voice cast is the same for every actor, humanoid or dragon:

1. The caster sets the graph bool `bWantCastVoice`. A voice cast needs the recovery at 0. The graph
   answers with `BeginCastVoice`, and the game performs [`ActionVoice`](#voice-actions).
2. The shout's clock starts at the request. The graph's start event only lets the timed steps
   below run. When it comes late, the release comes on the first update after it.
3. At `fShoutTime1` (0.2 s) and `fShoutTime2` (0.9 s) the actor speaks a combat voice power line,
   by the number of words:

   | Time | One word | Two words | Three words |
   | --- | --- | --- | --- |
   | 0.2 s | `VoicePowerStartShort` | `VoicePowerStartLong` | `VoicePowerStartLong` |
   | 0.9 s | none | `VoicePowerEndShort` | `VoicePowerEndLong` |

   A line is picked from the topic's `INFO` records by their conditions. This is where a dragon's
   shouted words come from. The player's shout runs the same code; a key let go early skips the
   wait. The game performs `ActionVoiceRelease` at 0.2 s for one word, and at 0.9 s for more.
4. `Voice_SpellFire_Event` fires the spell, and the recovery starts: the word's recovery time x the
   actor value `ShoutRecoveryMult`. The event while the cast is not ready, or with no spell, ends
   the shout.
5. After the spell fires, the game reads the graph bool `IsShouting` on the first update where no
   voice line is still queued (or the spell is a concentration spell), the actor's 3D is loaded,
   and the voice caster holds no spell. When it is false, or the graph lacks it, the shout ends. A
   shout that has not ended 8 s after the request is cancelled: the voice cast, its sound, and the
   current speech stop. It performs no action, and `bWantCastVoice` turns false. This timeout also
   runs before the cast starts and before the spell fires. A cancel keeps the recovery and the
   fired spell; a shout cancelled before firing has neither.

### Voice actions

The voice has its own default actions. The idle tree of each one picks the event for the body, by
its conditions. The player, an NPC, and a dragon run the same steps.

| Action | When | Dragon | Person |
| --- | --- | --- | --- |
| `ActionVoice` | The graph raises `BeginCastVoice` | `shoutStart`, or `shoutStartFireball` for a shout such as `DragonFireBallShout01` | `shoutStart` |
| `ActionVoiceRelease` | The release | `shoutRelease` | `MT_BreathExhaleShort`, or `CombatReady_BreathExhaleShort` with a weapon out |
| `ActionVoiceInterrupt` | The end of the cast time, the graph event `InterruptCast`, or another interrupt | `shoutStop` | `shoutStop` |

`ActionVoiceReady` has no idles, and a shout never performs it. The conditions read the equipped
shout, which the Shout package sets first. Whirlwind Sprint also reads `GetCurrentShoutVariation`,
0 to 2 for one to three words, on its release.

An action fails when no idle passes or when the graph refuses the event. A failed start is ignored,
because a shout has no charge time. A failed release breaks the cast off: the game performs
`ActionVoiceInterrupt`, and the shout ends without its spell. A dragon's graph raises
`Voice_SpellFire_Event` in the exhale that `shoutRelease` starts, so without the release no spell
comes.

Papyrus `Cast` and `RemoteCast` of a word's spell use the instant caster: no voice cast, no lines,
no graph events, and no recovery.

Outside a Shout package, the combat AI lists a shout as one of its usable items. Only shouts in
the base `NPC_` spell list count, at the highest word slot with a spell, and only when the race's
`QNAM` has `Voice`. A shout is a candidate only while the actor's voice recovery left is at most
`fCombatInventoryShoutMaxRecoveryTime` (5 s), so a shout with no recovery left always is. The
combat AI casts it only when the recovery left is 0 and the graph bool `bVoiceReady` is true; a
graph without it reads false, so such a body never shouts in combat. The [shout
loop](../combat/npc-shouts.md) of a fighter tries every 0.25 s, with a chance per pass, and it
waits 1 s after a shout. The 8 s limit of step 5 counts before and after the spell fires. A chosen
shout holds the voice for at least
`fCombatInventoryMinEquipTimeShout` (3 s) ([combat equipment choice](../combat/equipment.md)).
`fCombatShoutShortRecoveryTime` and `fCombatShoutLongRecoveryTime` are never read.

## Rumble

A shout rumbles every controller with haptics, when the Gameplay page's Vibration switch is on.
Each word count has its own `fShoutRumble{Big,Small}Motor{Duration,Frequency}V1` to `V3`. The big
motor plays on the left handle and the small one on the right; a pad with one actuator plays the
stronger of the two.
