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
actor is under [actors](#actors).

Not usable: `MSTT`. An automatic `DOOR` has no test of its own: the model of `AutoLoadDoor01` has no
collision, so the pick never hits it. A door reference marked inaccessible (header `0x100`) can be
picked, but it shows no prompt and refuses use. An `ACTI` with "ignore object interaction" works for
the player. The fields are on the [world records](../formats/world-records.md) page.

## Picking a target

### In the game

The game finds the target with one sphere cast along the view direction of the world camera. The
sphere has a radius of 16 units. The cast skips the player's own body. The start point depends on
the view:

| Camera | Start point |
| --- | --- |
| First person | The position of the first-person camera |
| Third person, on a horse or dragon, bleedout | That position, plus the sideways and upward part of the over-the-shoulder offset, turned with the camera |
| Furniture and other special views | That position alone |

The zoom and the forward part of the offset are not used, so zooming out does not shorten the
reach.

| Reach | Cast length | Activate limit |
| --- | --- | --- |
| Normal | 180 | 180 |
| A telekinesis effect is active | the larger of 180 and the telekinesis range | 180 |
| Commanding a follower | 2,100 (`fFavorRequestPickDistance`) | 2,100 |
| The target's race is "extra large" (dragons, giants, mammoths) | as above | 500 |

All values are in game units, and game settings control the 16, 180, and 500. The telekinesis
range is 15 feet, at 22 units per foot, so 330 units; perks change it. A loose physics object
past the activate limit but inside that range becomes the telekinesis target only, and the
activate target is then none. The [distance table](#the-distance) says what each test measures.

The limit of 500 does not lengthen the cast. So it matters only while a telekinesis effect makes
the cast longer than 180 units.

Only physics collision can be hit, so an object without collision is never picked. A trigger volume
can be hit too, when it has a shape and lies on a layer that the pick meets.

#### The layers it meets

The cast has its own collision layer (44). Before each pick, the game sets the list of layers that it
meets. The list is fixed in the program, and the collision layer record for layer 44 in `Skyrim.esm`
has no effect here. The line of sight of the fuzzy test uses the same list.

| Meets | Does not meet |
| --- | --- |
| static (1), animated static (2, door leaves), transparent (3), clutter (4), weapon (5), projectile (6), biped (8), trees (9), props (10), terrain (13), trap (14), non-collidable (15), ground (17), portal (18), small debris (19), transparent small animated (28), character controller (30), dead biped (32), biped without controller (33) | unidentified (0), spell (7), water (11), trigger (12), cloud trap (16), large debris (20), acoustic space (21), actor zone (22), projectile zone (23), gas trap (24), shell casing (25), transparent small (26), invisible wall (27), ward (29), stair helper (31), 34 to 47, and every layer from 48 up |

The pick ignores the "no collision" mark on a body: the layer alone decides.

#### Clickable volumes

An activator can be only a box or a sphere (`XPRM`). On layer 15 it is a clickable volume, such as
`PlayerBookShelfClickTrigger` or `MannequinActivateTrig`. The game data holds 388 of them, and 387
have a name.

- It wins only through the fuzzy test, because it has no drawn model.
- A box without rotation is a region without a shape, so no cast ever meets it, on any layer.
- Normal triggers are on layer 12 or 22. They play no part, and they block no line of sight.
- The name is tested only on the winner. So a volume without a name on a met layer can take the
  place of a real object. The data holds two: `MQ204HrothgarPushbackTRIG` (layer 3) and
  `DLC1VQ01PuzzleControllerScriptTrigger` (layer 15).
- The box of a `CollisionMarker` is a fixed body, not a volume. Its layer is its `XTRI`, or 3
  without one.

#### The two tests

```mermaid
flowchart TD
    A[Sphere cast: every hit, sorted by distance] --> C{Kind of body}
    C -- "clutter, weapon, a static mesh in a MOPP tree, CollisionMarker" --> D[Ray against its collision shape, for up to 10 bodies]
    C -- anything else --> E[Ray against its drawn 3D, for up to 10 references]
    D --> F[Nearest exact hit]
    E --> F
    F --> G{Valid target?}
    A --> H["Fuzzy test: hits not on static, terrain, ground, or portal layers"]
    H --> I[Smallest side distance to the centre line, with a clear line of sight]
    G -- no --> J[Fuzzy winner, if valid]
    G -- yes --> K{Fuzzy winner differs?}
    I --> K
    I --> J
    K -- same object --> L[Keep it, with the shorter distance]
    K -- fuzzy is a carryable item, exact is not --> M[Fuzzy winner]
    K -- otherwise --> N[Exact hit]
```

A hit body maps to its scene node, and the game walks up the node parents to the placed reference
that owns them. So a hit on a moving door leaf targets the door. A hit is skipped when any node on
that path is hidden, or when a perk's "Filter Activation" entry point refuses the object.

The fuzzy test is on by default; a game setting turns it off. Its line-of-sight check runs for at
most 5 candidates. It is how a door behind a wall's edge can still be targeted: the wall is the
nearest exact hit, it is not valid, and the door wins through the fuzzy test when no collision shape
lies on the line to its contact point. The fuzzy test also leaves out the controller body of a
sitting or sleeping actor, and a projectile without a body. The reach limit is applied last, to the
winner only: when the winner is too far, no second object is tried. Carryable items are weapons,
armour, books, notes, scrolls, ingredients, potions, misc items, apparatus, ammunition, keys, soul
gems, and lights marked carryable.

Refused targets: an object with an empty display name, any static or static collection, and a light
that cannot be carried. An actor that sits or sleeps in furniture with marker flag bit 25 is refused
too ([hidden sitters](furniture.md#hidden-sitters)). A moveable static is not refused here. Disabled
and deleted references have no collision, so the cast cannot reach them. Dead actors are valid
targets.

#### Which shape the exact test meets

The exact test never takes the hit of the sphere as it is. It sends a thin ray along the view
direction against one of two things:

| Tested by | When |
| --- | --- |
| The collision shape of that body | The body is on the clutter layer (4) or the weapon layer (5); or on the static layer (1) with a MOPP tree (`bhkMoppBvTreeShape`, the search tree around a triangle mesh) as its outermost shape; or its base is `CollisionMarker` (`000021`) |
| The [drawn model](#the-test-against-the-drawn-model) of the whole reference | Every other case, such as a body on the static layer with a convex hull, a box, or a list of shapes |

The record type plays no part, except for `CollisionMarker`.

An object that its own ray misses blocks nothing. The test goes on through every hit of the cast,
and the nearest exact hit wins. It is not skipped when it has no use: a wall that the ray hits
leaves the exact test without a target.

Example: the wall piece `WRShIntStrDoor01` has a doorway. Its collision is one convex hull on the
static layer, which also fills the doorway. Its drawn model has no triangle there. So the ray passes
through the doorway, and the exact test finds the door behind it.

Terrain belongs to no reference and has no exact test `[likely]`.

#### The line of sight of the fuzzy test

The line runs from the start point of the cast to the point where the sphere touched the candidate.
It is tested against collision shapes, not against the drawn model, on
[the layers of the cast](#the-layers-it-meets). So terrain, a hull over a doorway, and a clickable
volume all block it. It is clear when it meets nothing, or when its nearest hit is the candidate. In
the example above, the hull blocks the line to the door. The player has to aim at the door itself,
and the 16 units beside the line do not help.

#### A shape around the start point

The start point can lie inside a shape, for example when the player stands in a doorway that the
hull of the wall piece fills.

| Shape around the start point | The thin ray and the line of sight | The sphere |
| --- | --- | --- |
| Convex hull | Leave it without a hit | Does not meet it |
| Box | Leave it without a hit | Meets it at the nearest point of its nearest face |
| Sphere | Leave it without a hit | Meets it at the surface point straight out from the centre through the start point |
| Triangle mesh | Hit its triangles from inside | Meets each triangle within 16 units |

Each part of a list of shapes follows its own row `[likely]`. The fuzzy test uses only the contact
point. So a player inside a clickable box can use it while the nearest face is the best candidate.
Hits at the start point come before all others in the list, sorted by their distance.

#### The distance

| Winner | Distance, from the start point |
| --- | --- |
| Exact, drawn model | To the triangle that the ray hits, or to the centre of the sphere of a skinned shape |
| Exact, collision shape | To the point where the thin ray hits the shape |
| Fuzzy | To the point where the sphere touched the object |
| The same object in both tests | The shorter of the two |

The cast length does not cut the ray against the drawn model. The reach limit is still tested.

The game stores the position of the target as the start point plus the view direction times this
distance. So for a fuzzy winner it is a point on the centre line, and not the contact point.

#### Actors

- The sphere cast meets an actor in two ways: its character controller body (layer
  `L_CHARCONTROLLER`), or one of its ragdoll hit bodies (layer `L_BIPED`).
- The exact test for an actor is a ray against its [drawn model](#the-test-against-the-drawn-model),
  not against a collision shape.
- An actor hit that fails the exact test can still win the fuzzy test: one of its collision bodies
  lies within 16 units of the centre line, and the line of sight is clear.
- So a horse can be picked anywhere on its body: head, rump, or legs. The distance of an exact hit on
  it is the distance to the centre of a sphere, not to its skin.
- A race with flag `0x40000` puts its hit bodies on `L_BIPED_NO_CC` (33). The cast meets that layer
  too, so a living dragon can be picked at its head or a wing. These races are the dragons, the
  wisps, the ice wraiths, the swarms, and the magic anomaly ([race data](../formats/race-data.md)).
- The reach is the same as for any object: 180 units, with the limit of 500 above for an "extra
  large" target race.

#### The test against the drawn model

A shape without a skin is tested triangle by triangle, where its node is now. Both sides of a
triangle count, and the texture's transparency does not, so an empty part of a leaf card is a hit. A
sword, a shield, or a quiver on an actor is such a shape when its mesh has no skin. A hit on it is a
hit on the actor.

A skinned shape is tested by a bounding sphere, never by its triangles. This holds for every object,
not only for an actor:

- The sphere is the smallest one around the spheres of all the shape's bones, with the bones where
  they are now. So it follows the present pose.
- The ray must cross the sphere or start inside it, and the centre must not lie behind the start
  point.
- The hit distance is the distance from the start point to the centre of the sphere. So a wall
  nearer than the centre wins, also when a part of the sphere is in front of the wall.

The pick walks the node tree and leaves out, with everything below it:

- a hidden node or shape;
- one whose bounding sphere has a radius of 0;
- one whose sphere centre is farther from the start point than its radius plus the cast length.

All children of a switch node are tested, unless they are hidden.

The whole model of the reference is tested, and not only the node whose body was hit. An object
without triangles has no exact hit here, so it can only win through the fuzzy test.

The target is picked again in each player update, every frame, not only after the view moves.
The "Filter Activation" test runs on each hit the pick considers. While a pausing menu is open
the update is skipped, and the old target and prompt stay. The HUD hears only when the target or
the telekinesis target changes.

While the activate control is disabled, as by a script during the opening cart ride, the pick does
not run. Each update clears it: no activate target, no telekinesis target, no position. The same
happens when the camera is not in first or third person. So no prompt shows while activation is
off.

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
