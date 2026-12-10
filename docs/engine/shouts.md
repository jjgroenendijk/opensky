---
type: Subsystem
title: Shouts
description: How the player's shout key, the behaviour graph, and the shout records work
  together; how words are learned and unlocked with dragon souls; how the cooldown is timed;
  and where OpenSky differs from the game.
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
  with `openskycli`.

## What the player knows

The Papyrus shout natives keep the player's words and shouts in the script state ([script
state](papyrus-script-state.md#words-and-shouts)).

- A shout is known when `Actor.AddShout` gave it, or when one of its words is known.
- Words unlock in order. The shout can use the words from the first one up to the first locked
  word.
- Unlocking a learned word spends one `Dragon Souls`, the same actor value the Dragonborn altar
  spends.

The Shouts section also shows how fast the world and the player run while a Slow Time effect is
on the player ([Slow Time](magic-archetypes.md#world)).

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
2. While the player inhales, the engine writes `bWantCastVoice` true. `0_master.hkx` turns the
   rise into `BeginCastVoice` with a `BSEventOnFalseToTrueModifier`, and the graph plays the
   inhale.
3. The key comes up, or the hold reaches the last unlocked word. The engine raises
   `shoutRelease`, and the graph plays the exhale.
4. The exhale clip raises `Voice_SpellFire_Event` (two clips spell it `Voice_Spellfire_Event`).
   The spell of the shouted word fires on that frame, at full power and with no magicka cost.
5. The cooldown is the word's recovery time times `Shout Recovery Mult`, whose base is 1.

The hold picks the words, counted from the request. At `fShoutTime1` (0.2 s) with the key still
down, the shout takes the highest unlocked word: with one word it fires there, with more the
player says `VoicePowerStartLong`. At `fShoutTime2` (0.9 s) with the key down, it takes the
highest word again and fires it. A key let go before 0.2 s gives one word, and one let go between
0.2 s and 0.9 s gives two. The player speaks the same voice power lines as an NPC
([An NPC shout](#an-npc-shout)): with a long shout the second line comes at the release.

## An NPC shout

The Shout package procedure (<https://ck.uesp.net/wiki/Shout_(Procedure)>) has five parameters:

| # | Type | Name | Use |
| --- | --- | --- | --- |
| 0 | Single reference | Location | Not read by the shout step |
| 1 | Target selector | Shout | A specific `SHOU`, or the shout type (0x1C) |
| 2 | Single reference | Target | Who to shout at; with none, the procedure waits |
| 3 | Bool | Hold When Blocked | Missing means false |
| 4 | Bool | Just Headtrack | Missing means false |

The shout type takes the first shout in the actor base's `NPC_` spell list that passes one more
check, which is not known. Any other selector, or
no match, fails the procedure. `dunCGAlduinPerchShoutTemplate` names `DragonFireBreathShout01`,
with Just Headtrack on.

Each update the actor looks at the target and equips the shout. It is ready when:

- without Just Headtrack, the actor turns its body and faces the target within
  `fAIShoutToleranceDegrees` (5°);
- with Just Headtrack, the body does not turn and the actor does not go to the location; the head
  turns to the target, and the actor is ready at once. An aim time rises by the frame time while
  the head's yaw and pitch to the target are both within 5°, falls (to no less than 0) outside,
  and stops at `fAIShoutMinAimSeconds` (2 s), but nothing reads it;
- with Hold When Blocked, no other actor blocks the shout. An actor blocks when it is nearer to
  the shouter than the target, by straight 3D distance, and the yaw to it is within 10° of the
  shouter's own body heading. Pitch does not count. The shouter, the target, disabled actors, and
  dead or downed ones never block; allies and neutrals do. While blocked, the procedure waits and
  tests again on each update.

Once ready, and when the voice is free, the actor casts the shout at the target. When the voice is
already busy at that moment, the procedure stops that cast and ends without a shout. A refused
start is tried again on the next update. The procedure then waits for the spell to fire and the
voice to be free, and is done. When the voice goes idle for 4 s without the spell firing, the
procedure starts again from its first step. The 4 s is built into the game, not a setting.

An NPC always shouts the highest word slot, from 3 down to 1, that has both a word and a spell.
No NPC path checks which words are unlocked, and the procedure has no word count.

The voice cast is the same for every actor, humanoid or dragon:

1. The caster sets the graph bool `bWantCastVoice`. A voice cast needs the recovery at 0. For a
   dragon the idle tree picks `shoutStart`, or `shoutStartFireball` by a condition.
2. The shout's clock starts at the request. The graph's start event only lets the timed steps
   below run.
3. At `fShoutTime1` (0.2 s) and `fShoutTime2` (0.9 s) the actor speaks a combat voice power line,
   by the number of words:

   | Time | One word | Two words | Three words |
   | --- | --- | --- | --- |
   | 0.2 s | `VoicePowerStartShort` | `VoicePowerStartLong` | `VoicePowerStartLong` |
   | 0.9 s | none | `VoicePowerEndShort` | `VoicePowerEndLong` |

   A line is picked from the topic's `INFO` records by their conditions. This is where a dragon's
   shouted words come from. The player's shout runs the same code; a key let go early skips the
   wait.
4. `Voice_SpellFire_Event` fires the spell, and the recovery starts: the word's recovery time x the
   actor value `ShoutRecoveryMult`. The event while the cast is not ready, or with no spell, ends
   the shout.
5. After the spell fires, the game reads the graph bool `IsShouting` on the first update where no
   voice line is still queued (or the spell is a concentration spell), the actor's 3D is loaded,
   and the voice caster holds no spell. When it is false, or the graph lacks it, the shout ends.
   A shout that has not ended 8 s after the request is cancelled: the voice cast, its sound, and
   the current speech stop. This timeout also runs before the cast starts and before the spell
   fires. A cancel keeps the recovery and the fired spell; a shout cancelled before firing has
   neither.

Papyrus `Cast` and `RemoteCast` of a word's spell use the instant caster: no voice cast, no lines,
no graph events, and no recovery.

Outside a Shout package, the combat AI lists a shout as one of its usable items. Only shouts in
the base `NPC_` spell list count, at the highest word slot with a spell, and only when the race's
`QNAM` has `Voice`. A shout is a candidate only while the actor's voice recovery left is at most
`fCombatInventoryShoutMaxRecoveryTime` (5 s), so a shout with no recovery left always is. The
combat AI casts it only when the recovery left is 0 and the graph bool `bVoiceReady` is true; a
graph without it reads false, so such a body never shouts in combat. Until then it waits and
tries again. A chosen shout holds the voice for at least
`fCombatInventoryMinEquipTimeShout` (3 s) ([combat equipment choice](combat-equipment.md)).
`fCombatShoutShortRecoveryTime` and `fCombatShoutLongRecoveryTime` are never read.

## Rumble

A shout rumbles every controller with haptics, when the Gameplay page's Vibration switch is on.
Each word count has its own `fShoutRumble{Big,Small}Motor{Duration,Frequency}V1` to `V3`. The big
motor plays on the left handle and the small one on the right; a pad with one actuator plays the
stronger of the two. The frequency setting is used as the strength, which is OpenSky's reading.
`openskycli game state player` shows the last rumble under `lastRumble`, with its `cause`
(`shout` or `weapon`), and the sound motors under `soundRumble`. Weapons and sounds rumble too
([sound mix](sound-mix.md#rumble)).

## Where OpenSky differs from the game

- A save keeps the time left of the cooldown, on the player's script state
  ([SCRS](../formats/opensky-save-world-chunks.md#scrs-script-state)), not its full length. The
  readout after a load shows the time left as the length.
- When no graph raises `Voice_SpellFire_Event` within 1.5 s of the release, the spell fires
  anyway. This keeps a shout working on a body with no graph. The game has no such wait.
- The graph picks the exhale clip; the engine does not tell it how many words were shouted.
- An NPC's Shout package turns the actor to the target and casts the shout. It does not read
  Hold When Blocked or Just Headtrack, so it never waits for a clear line and always turns the
  body.
- An NPC's voice cast does not read `bVoiceReady` or `IsShouting`, and the combat AI does not
  check the 5 s recovery limit before it picks a shout.
- The player speaks no voice power lines; only an NPC does.
