---
type: Game Behaviour
title: Interaction targeting
description: How the use key picks a target along the view ray, what each record type offers, which
  activations the game refuses, how plants are harvested, and how the HUD shows the target.
tags: [engine, interaction, collision, streaming]
---

# Interaction targeting

## What can be used

The game's prompt shows the reference's display name: a quest alias name or a custom name when there
is one, else the base `FULL` ([display names](../ui/journal.md#display-names)). A tempered item adds
its quality word.

| Base | Action |
| --- | --- |
| `DOOR` | Open |
| `CONT` | Search. The use key opens the container menu on it |
| `ACTI` | Activate. `RNAM` replaces the word |
| `TREE` | Harvest |
| `FLOR` | Harvest. `RNAM` replaces the word |
| `TACT` | Talk |
| `FURN` | Activate. A bench with `WBDT` also opens a [crafting](../items/crafting.md) session |
| `MISC`, `WEAP`, `AMMO`, `ALCH`, `INGR`, `BOOK`, `KEYM`, `SLGM`, `APPA` | Take |

An actor is not in this table: a living one is Talk, a dead one Search, which opens the container
menu on its inventory ([ragdoll](../physics/ragdoll.md#looting-a-corpse)). How the cast finds an
actor is under [actors](activation-pick.md#actors).

Not usable: `MSTT`. An automatic `DOOR` has no test of its own: the model of `AutoLoadDoor01` has no
collision, so the pick never hits it. A door reference marked inaccessible (header `0x100`) can be
picked, but it shows no prompt and refuses use. An `ACTI` with "ignore object interaction" works for
the player. The fields are on the [world records](../formats/world-records.md) page.

## Picking a target

One sphere cast along the view direction finds the target. An exact test and a fuzzy test then
choose between the objects it met. The rules are on the [activation pick](activation-pick.md) page.

## Activation

A bed is a `FURN` whose model has a sleep marker (animation type 2). Its prompt reads "Sleep",
and using it opens the [rest menu](sleep-wait.md).

### Prompt of an actor

The pick stops at an actor. It has no test for a hostile one, so nothing behind it can be used. The
prompt tests for a fight with the player, and not for hostility. The first row that fits decides:

| Case | Prompt |
| --- | --- |
| The actor fights the player, and the player gives no order | None |
| Another actor commands it, and it is no horse | Its owner and its name ([commands](../ui/activate-prompt.md#commands-and-dialogue)) |
| The player gives a follower an order | Attack |
| The actor is dead | Search |
| The player stands | Talk, when the race allows it, else none |
| The player sneaks, and the actor is a teammate | As when the player stands |
| The player sneaks | Pickpocket, when the race allows it, else none |

Example: a bandit that has not noticed the player shows "Talk" and "Bandit", although it is hostile.
The prompt is empty while it attacks the player, and it is back once the fight has stopped, also when
the bandit still holds its weapon. A villager who fights a bandit keeps the Talk prompt.

The start or the end of a fight does not rebuild the prompt while the target stays the same. The old
text can stay until the player looks away and back ([HUD](#hud)).

Not tested: a hostile actor that fights somebody else, one that flees, and a sneaking player in
front of an actor that fights.

### A name from an alias only

An object whose base has no name, but that a quest alias names, can be picked and shows that name.
But the use tests the name of the base. With no base name it is refused with the "failed" sound.
Actors, talking activators, and water skip this test. For doors, an NPC is refused too.

### Activate parents

A reference with `XAPR` children passes its activation on to them
([Papyrus activation](../scripting/papyrus-activation.md)). Each child has a delay in seconds
(Creation Kit wiki "Reference", <https://ck.uesp.net/wiki/Reference>). A child with a delay
above 0 activates once that many seconds of world time have passed, so a menu pause holds it.
A reference with `XAPD`
"Parent Activate Only" refuses every activator that is not one of its parents, and shows no text
([refused activations](#refused-activations)).

## Refused activations

The game checks a press in this order, and the first case that fits ends it:

1. Activation is switched off: nothing happens. While the player commands a follower, the press goes
   to the command.
2. The object is destroyed, its base [has no name](#a-name-from-an-alias-only), or it is an
   inaccessible door: refused. An actor is never "destroyed" here. A nameless door is refused for
   everybody, and any other nameless object only for the player. Activators, plants, and furniture
   with a water type pass, and so do talking activators.
3. The object has "Parent Activate Only", and the activator is not one of its activate parents:
   refused.
4. The `OnActivate` event is sent. An object with blocked activation stops here.
5. The activate children are activated, except when the player uses furniture.
6. The object's own use runs. The [lock](#locks) check is part of it, so a locked door still sends
   `OnActivate`.

An [ash pile](../scripting/papyrus-activation.md#ash-piles) passes the use on to its actor before
all of these.

### The use of an actor

In order:

| Case | What happens |
| --- | --- |
| It is dying | Refused |
| The end step of a spoken line runs, for any actor in the game | Refused |
| Its scene blocks activation | Refused, with `sSceneBlockingActorActivation` |
| It is alive, is no mount, and has a commander, also when that is the player | Refused |
| Its whole body fades in or out | Refused |
| It is unconscious or paralysed | Refused |
| It flees, is no mount, and does not fight the player's group | Refused |
| It is a follower in combat | Nothing. The use counts as a success |
| It is in combat, in bleedout, or half in or out of a seat | Nothing |
| It is reanimated | Refused |
| It is dead | Its inventory opens |
| The player sneaks, and it is no teammate and not commanded by the player | Pickpocket. An NPC that already caught the player refuses, with `sNoPickPocketAgain` |
| It cannot talk | Nothing. The use counts as a success |
| It is a [mount](riding.md#the-use-key-on-a-mount) | The player mounts it |
| It is hostile, and it is no guard | Combat starts |
| It is alive, and at least 87.5 % of it is under water | Nothing. The use counts as a success |
| Any other case | The talk opens |

An NPC that uses a hostile NPC attacks it.

The end step of a line starts when the voice of the line ends, or when the player skips the line. The
End fragment of the response then runs, and the step lasts until it has returned. It is one switch
for the whole game, so every actor refuses while it is on. The countdown after a conversation is not
part of it.

The commander test comes before the combat test. So a summoned creature is refused with the sound,
also in combat, and the player's own summon is refused too.

A body fades in or out in these cases:

| Fade | Begins | Ends |
| --- | --- | --- |
| Out, load door | An NPC activates a load door | The NPC goes through the door |
| Out, automatic door | An NPC comes within 150 units of an automatic load door | It passes the door, or the walk stops |
| In | The actor's 3D loads, it is enabled or brought back to life, or it arrives through a door | It is fully visible |
| Out, summoned creature | Its time is over | It is disabled |
| Out, dead body | The game cleans up old bodies | It is deleted |
| Out, then in | A teleport in combat, a script `Reset` of a dead actor to another place, or the camera hides it | It is fully visible |

A full fade takes 0.5 s, and that of a summoned creature `fSummonedCreatureFadeOutSeconds` (1.5 in
`Skyrim.esm`). The refusal lasts for the whole fade, and while the actor stays invisible between out
and in. A dead body that fades refuses too. Only an actor at the highest AI level has a fade state.

The part under water is `(water height - Z of the actor) / actor height`, kept within 0 to 1. The Z
is the actor's position, at its feet. The height is that of the bounding box in its skeleton or
model, or else of the base record's object bounds, times the reference scale and the NPC's height.
The present pose does not change it. The water height is that of the water the actor is in. Without
one, an exterior uses the height of its cell, and then the default height of the worldspace. This
test is the last one, so a dead body or a pickpocket target under water works as normal. Whether the
player is under water plays no part, and no other kind of object has a water test.

`OnActivate` is sent in every one of these cases, because it comes before the object's own use. The
talk itself has more tests of its own ([who cannot start a
conversation](../dialogue/mode.md#who-cannot-start-a-conversation)).

### The use of furniture

In order:

| Case | What happens |
| --- | --- |
| The player already sits in furniture | The player gets up |
| The furniture is for NPCs only | Refused |
| The player is in combat | `sCombatCannotActivate` |
| A bed with no free place, after the checks for using a bed | `sObjectInUse`. The owner check comes after it |
| Other furniture with no free place | `sFailedActivation` |

### The failed sound

"Refused" in the tables means that the failed sound plays. It is the default object `NASD`
("No-Activation Sound"), which names `UIActivateFail`, and it plays as a UI sound. Every refusal has
the same sound. It also plays when the use key has no target.

These play it too:

- a refusal before the object's own use: a destroyed or nameless object, an inaccessible door,
  "Parent Activate Only", and a blocked activation;
- a kind of object with no use, such as a static;
- a door that leads nowhere, with a notice;
- a locked door or container, also when the lockpicking menu opens.

These are silent:

- furniture refused for combat, or because it has no free place: only the notice shows;
- an actor in combat, in bleedout, or half in or out of a seat, and one that cannot talk;
- an actor the player wants to talk to that is at least 87.5 % under water;
- an `ACTI`, and a use that opens a perk's choice menu;
- a use while the activate control is off. Only character creation shows a notice, "hands are
  bound".

A failed harvest has its own sound, the default object `HVFS`.

### What the game never shows

A child player is not tested. The game never shows `sNoChildUse`, `sNoTalkFleeing`,
`sNoTalkUnConscious`, `sActivateCreatureCalmed`, `sActivateNPCCalmed`, and `sRemoteActivation`.

## Locks

A door or container with `XLOC` lock data checks the lock at the start of its own use, after its
`OnActivate` event. A carried key
unlocks it and the press goes on. A pickable lock opens the lockpicking menu instead; a "requires
key" lock refuses. The prompt shows the level on [its third
line](../ui/activate-prompt.md#the-third-line). See [locks](locks.md).

## Harvesting

Activating a `FLOR` or `TREE` reference gives its `PFIG` produce. A produce that names an `LVLI`
gives the list's pick.

Each harvest rolls the plant's `PFPC` chance for the season of the game date. The CK wiki says the
produce is given "depending upon the harvest chance set for that season"
([Flora](https://ck.uesp.net/wiki/Flora)). A failed roll gives nothing, and the plant still reads as
harvested. The seasons follow the Tamriel months in [UESP
Lore:Calendar](https://en.uesp.net/wiki/Lore:Calendar): spring is First Seed to Second Seed, summer
is Midyear to Last Seed, fall is Hearthfire to Sun's Dusk, and winter is Evening Star to Sun's Dawn.
Six vanilla plants, such as `ChickenNest`, have 0 in every season. They still give produce in the
game, so a plant with no chance in any season always yields. Mod Ingredients Harvested ([perk entry
points](../progression/perk-entry-points.md)) sets how many times a yield is granted.

## Grow back

A harvested plant grows back when its cell resets ([cell reset](cell-reset.md)): the
player leaves the cell, stays away for `iHoursToRespawnCell` game hours, and comes back. The
install has 240 hours, which is 10 game days.

## HUD

### In the game

The texts are on [the activate prompt](../ui/activate-prompt.md) page.
The prompt text is not rebuilt every frame. A "crosshair changed" mark is set by: a new activate
or telekinesis target, the follower "Wait Here" display turning on or off, a door unlocked, an
actor dying (with a kill move or not), an object grabbed or released or let go by telekinesis,
the dialogue view closing, a HUD reset, and a few other player state changes. The next update
rebuilds the text and clears the mark:

```mermaid
flowchart TD
    A{Activation disabled?} -- yes --> B[Empty prompt]
    A -- no --> C{Filter Activation refuses the target?}
    C -- yes --> B
    C -- no --> D[Target's action word, such as Ride]
    D --> E{Set Activate Label gives text?}
    E -- yes --> F[That text alone]
    E -- no --> G[Word and name]
    F --> H{Telekinesis target only?}
    G --> H
    H -- yes --> I[The name alone]
    H -- no --> J[Send the text]
```

While activation is disabled the mark is set in every update, so the empty prompt is sent every
frame. "Activate" perk entries do not change the prompt. They are worked out only when the player
presses activate, to build the "What would you like to do?" choice. Adding a perk, or a perk
condition changing, does not rebuild the prompt while the target stays the same. Only "Filter
Activation", which runs in the pick, can: when it starts or stops refusing the object, the pick
result changes.
