---
type: Subsystem
title: Unverified combat values
description: The combat values and rules OpenSky chose without a source, with the page that
  explains each one.
tags: [engine, verification, combat]
---

# Unverified combat values

The combat part of the [unverified values](../unverified-values.md) list. The same rules
apply: each row names the value, OpenSky's choice, and the page with the detail.

| Value or rule | OpenSky's choice | Page |
| --- | --- | --- |
| How wide the front of a blocking target is, for the hit's "blocked" flag | A quarter turn to each side | [hit reactions](hit-reactions.md#in-opensky) |
| Which weapon can be too close in the combat weapon choice | Only one with a minimum range, a bow or crossbow | [combat equipment](../../skyrim/combat/equipment.md#scores) |
| How far apart NPC foes are found | Within 4096 units | [combat loop](loop.md#npc-foes) |
| NPC foe search in a complex scene | Always 1 to 2 s; the game's complex-scene test is not built | [combat loop](loop.md#npc-foes) |
| How near a death an actor counts as its witness | 2048 units, with no detection check | [combat detection dialogue](detection-dialogue.md#in-opensky) |
| How long a package waits before it starts again after its walk gave up | 10 s | [package schedules](../ai/package-schedules.md#in-a-session) |
| When a conversation speaker is asked to walk to its partner again | After 1 s in which it moved less than 8 units | [random conversations](../dialogue/random-conversations.md) |
| Trainer tier thresholds | Journeyman from a maximum of 50, Expert at 75, Master above 75 | [training](../../skyrim/progression/training.md#training-menu) |
| Time-span tag hours | Midnight 23-1, night 1-5, sunrise 5-8, morning 8-12, afternoon 12-17, sunset 17-19, evening 19-23 | [journal](../ui/journal.md#text-replacement) |
| Global tag number format | A whole value as an integer, else two places, whatever the global's type | [journal](../ui/journal.md#text-replacement) |
| `<Global.Meridiem>` words | "AM" and "PM", from no setting | [journal](../ui/journal.md#text-replacement) |
| `fTrackSpeed` unit | Radians per second, a cap on the head-tracking turn speed | [head tracking](../animation/head-tracking.md) |
| Compass marker minimum opacity | 50 percent, at and past `iMapMarkerFadeStartDistance` | [world map](../ui/world-map.md) |
| Music type without `PNAM` | Ranks as priority 100, the lowest | [music](../audio/music.md#scripted-music) |
| `RNAM` reference whose base is not a static, or has no bounds | Stays a large reference without the size test | [distant LOD](../world/distant-lod.md#large-references) |
| Image space cross-fade curve | Linear rise and fall over the script's fade time | [image space](../rendering/image-space.md) |
| Terrain LOD cut skirt depth | 1000 units per level step: 1000 at level 4 up to 4000 at level 32 | [distant LOD](../world/distant-lod.md#skirts) |
| Dual power attack stamina | The sum of both weapons' power attack costs | [melee combat](../../skyrim/combat/melee.md#the-left-hand) |
| Dual strike damage | Each weapon lands one blow on the contact frame, right first | [melee combat](../../skyrim/combat/melee.md#the-left-hand) |
| Melee cast volume | Half height 0.25 x capsule height, radius 0.75 x capsule radius; used for objects, and for actors when the cone holds nobody | [melee combat](melee.md) |
| Melee clear line | From the top of the player's body to the top of the target's | [melee combat](melee.md) |
| `fInitialPowerAttackDelay` section | No source names its INI section, so every section is searched | [attack input](attack-input.md) |
| NPC combo chance | 0.3 per swing, at most 3 swings, no Offensive Mult term | [combat behaviour](behavior.md) |
| NPC back-off time | At most 2 s | [combat behaviour](behavior.md) |
| Assistance range | A helper is asked within 2,048 units of its ally; perception tracks only those pairs for the detection check | [combat](loop.md#who-an-assisting-actor-fights) |
| Resisted-arrest crime window | The 300 seconds after resisting arrest are game seconds, and every fight target counts as having AI | [combat](loop.md#who-an-assisting-actor-fights) |
| Combat setting formulas | Read from the setting names | [combat](loop.md) |
| Melee knockdown magnitude | The knockback slide speed over 69.99 | [impulses](../../skyrim/physics/impulses.md#hits) |
| Explosion knockdown magnitude | The `EXPL` force | [impulses](../../skyrim/physics/impulses.md#explosions) |
| Knockdown limb shares | Torso and head 1, upper limbs 0.75, lower limbs 0.5, hands and feet 0.25, by bone name | [ragdoll](../../skyrim/physics/ragdoll.md#knockdown) |
| Get-up fallback blend | 1 s when the graph runs no `hkbGetUpModifier` | [ragdoll](../../skyrim/physics/ragdoll.md#knockdown) |
| Actor splash | An actor splashes heavy going in, and not coming out | [impulses](../../skyrim/physics/impulses.md#water) |
| Kill camera timing | OpenSky's numbers | [kill camera](../camera/kill-cam.md) |
| Projectile settings | Formulas read from the setting names | [projectiles](projectiles.md) |
| Arrow gravity unit | Read as the record value with no scale | [projectiles format](projectile-records.md) |
| Trap scales, speed, repeat interval | OpenSky's numbers | [traps](../physics/traps.md) |
| Combat style choice | Not confirmed against the game | [combat style](combat-style.md) |
| Body parts on the head side of a cut | 30, 31, 41 to 44, 50, 55, 130 to 132, 141 to 143, 150 | [ragdoll](../physics/ragdoll.md#decapitation) |
| Cut head sphere | 10 units radius, 5 kg | [ragdoll](../physics/ragdoll.md#decapitation) |
| Cut head turn | 6 rad/s across the throw | [ragdoll](../physics/ragdoll.md#decapitation) |
| Kill cam focus | 96 units above the feet, times the actor's scale; a frame steps the shot by at most 0.1 s | [kill cam](../camera/kill-cam.md) |
| Splash ripple strength | 1 for a heavy splash, 0.6 for the others | [sky and water](../sky/water.md) |
| NPC archer ammunition and shot roll | Needs one arrow and spends none; the shot chance is rolled at the end of each gap between attacks | [archery](archery.md#npc-archers) |
| Spell-fire fallback | A hand whose graph raises no spell-fire event releases or starts its spell after 0.4 s | [spellcasting](../magic/spellcasting.md#casting-cues) |
| Bounced arrow | Flies on as a harmless projectile and lies where it lands; one that lands on an actor is gone | [projectiles](projectiles.md) |
| Close-range per-fighter distance | Both actors' radii | [combat style](combat-style.md) |
| Unreachable mark | A weapon or spell is out of range when its own reach is at most the mark, with body sizes on neither side | [combat movement](movement.md#unreachable-targets) |
| Score past the mark | A tenth, as for a target out of reach | [combat movement](movement.md#unreachable-targets) |
| Target moving away | A target moves away when its speed away from the actor is above 1 unit a second. An actor moves toward its target above the same speed | [combat style](combat-style.md) |
| Bare-hand block | Bare hands block only with a shield, and never bash | [combat blocking](blocking.md#in-opensky) |
| Block attack distance | The per-fighter distance is both actors' radii | [combat blocking](blocking.md#in-opensky) |
| `CSME` bash defaults | A missing bash value reads as 1 | [combat blocking](blocking.md#in-opensky) |
| Place distance | A place lies 8 units inside the striking distance | [combat movement](movement.md#in-opensky) |
| Place arc distance | The arc's width is worked out at the NPC's reach | [combat movement](movement.md#in-opensky) |
| `CSLR` default | A style without a strafe value reads as 0.2 | [combat movement](movement.md#in-opensky) |
| NPC bash clip | `1hm_blockbash.hkx`, or `shd_blockbash.hkx` with a shield | [combat blocking](blocking.md#in-opensky) |
| Per-hand roll order | The right hand rolls first; the left rolls only when it fails | [combat blocking](blocking.md#in-opensky) |
| `CSCR` flank defaults | A style without a flank distance or stalk time reads 0.2 for each | [combat movement](movement.md#in-opensky) |
| Flank goal | The free place nearest the NPC's bearing; the stalk jogs to `reach + 128` | [combat movement](movement.md#in-opensky) |
| Final advance | Within 256 units of the place distance, the advance walks at the target | [combat movement](movement.md#in-opensky) |
| Hit body number | A hit body with part number 0 (`P_OTHER`, such as the neck) counts as a body without a number, so no hit strikes it | [body parts](body-parts.md#the-struck-part) |
| Attacker without a weapon node | The struck body is the one closest to the point of contact, or without one to the middle of the attacker | [body parts](body-parts.md#the-struck-part) |
| Middle of an actor | The middle of its capsule, not of its model's bounds | [body parts](body-parts.md#blood-around-a-hit) |
| Blood spray ray | A sphere of radius 1 swept against static collision; the direction runs between the two middles | [body parts](body-parts.md#blood-around-a-hit) |
| Player detects an actor for battle music | Every fighting actor counts as detected by the player | [combat strength](strength.md#in-opensky) |
| Sprint speed of a race | The sprint setting, but never slower than the race's run | [combat approach](approach.md#in-opensky) |
