---
type: Subsystem
title: Opening cart ride
description: How the game drives the two prisoner carts of the opening quest MQ101 into Helgen - the cart horses' patrol packages by stage, the gate trigger boxes that set the stages, and which horses can fire them.
tags: [engine, quests, actors]
---

# Opening cart ride

The opening quest `MQ101` (`0003372B`) drives two carts into Helgen. Each cart is pulled by a cart
horse that walks a patrol package. Trigger boxes on the road set the quest stages, and the stages
switch the horses to their next patrol. All values on this page were read from `Skyrim.esm` and the
quest's scripts on the install.

## The horses

| Alias | Reference | Base |
| --- | --- | --- |
| `CartHorse1` | `MQ101Cart1HorseREF` (`000B9DF2`) | `MQ101CartHorse` (`000B9E1D`), race `CartHorseRace` (`000DE505`) |
| `CartHorse2` | `MQ101Cart2HorseREF` (`000BB971`) | `MQ101CartHorse` (`000B9E1D`) |
| General Tullius's horse | `MQ101TulliusHorse` (`000A9DE7`) | `MQ101Horse` (`000654E5`) |
| Hadvar's horse | `MQ101HadvarHorse` (`000654E1`) | `MQ101Horse` (`000654E5`) |

Cart 2 carries the player.

## Packages by stage

Each cart horse's alias holds these packages, highest priority first. The first one whose
condition holds runs.

| Package | Procedure | Runs while `MQ101` is at |
| --- | --- | --- |
| `MQ101StayAtCurrentLocationExterior` | Travel | stage 60 or later |
| `MQ101CartHorse<n>Patrol5` | Patrol | stage 37 up to 60 |
| `MQ101CartHorse<n>Patrol4` | Patrol | stage 30 or later |
| `MQ101CartHorse<n>Patrol3` | Patrol | stage 22 or later |
| `MQ101CartHorse<n>Patrol2` | Patrol | stage 20 or later |
| `MQ101CartHorse<n>Patrol1` | Patrol | stage 15 up to 20 |
| `DefaultStayAtCurrentLocationSkipFallout` | Travel | always |

Every patrol uses the template `PatrolStaticPathing` (`0001722F`), with a point radius of 50 units.
Its four Bool inputs are false, false, false, true: not repeatable, not started at the nearest
marker (an input static pathing ignores anyway), no horse riding, and static pathing. So each
patrol walks its markers once, as one smoothed path from where the horse stands
([static-pathing patrols](static-pathing-patrols.md)). It ends only at the last marker, and the
horse stands there until a later stage picks a new patrol.

Patrol1 runs at fast walk, 173.84 units a second, and has no Must Complete flag (horse 1 flags
`0x00103008`). Patrol2 and later run at walk, 125.11 units a second. The race `CartHorseRace` walks,
cannot swim, and never opens doors, so obstacle triangles are closed to it
([search](navigation.md#search)). Stage 15 comes from the scene `MQ101Scene1`: once the player's 3D
is loaded and stage 12 is done, a 2 s timer runs, then stage 15 is set.

## The routes

| Package | Markers |
| --- | --- |
| `MQ101CartHorse1Patrol2` (`000C28D5`) | `000BB973` (21406, -79363), `000BB975` (20853, -79361), end `000BB976` (20299, -79374) |
| `MQ101CartHorse2Patrol2` (`000C28D7`) | `000A9DD4` (22580, -79865), `000BB973`, `000BB975`, end `000BB976` |
| `MQ101CartHorse1Patrol3` (`000BB981`) | `000BB977` (20037, -79425), then the shared chain, end `000BB97B` (17926, -81652) |
| `MQ101CartHorse2Patrol3` (`000BF47A`) | the same markers as cart 1 |

The shared chain of Patrol3 is `000BB978`, `000BB979`, `000BB97A`, `000BB980`, `000BB97F`,
`000BB97E`, `000BB97D`, and `000BB97C`. Patrol4 starts at `000BF469` for both horses. Patrol5
starts at `000BF474` for horse 1 and `000BF472` for horse 2. The end fragment of Patrol5 sets stage
41 for horse 1 and stage 39 for horse 2.

Both carts are sent to the same end marker: `000BB976` from stage 20, and `000BB97B` from stage
22. The data never sends one cart on ahead of the other. The second cart stops behind the first
only because the first cart is in its way.

### When each horse switches

Setting a stage asks no horse to pick. Stage 22's fragment only enables a sound marker. So each
cart horse moves from Patrol2 to Patrol3 at its own next pick, and each horse has its own 15 s
timer ([when to pick again](package-schedules.md#when-to-pick-again)). Patrol2 has Must Complete
and no duration, so the timer does not change the package while the patrol is not done:

- A horse that already stands at Patrol2's last marker changes at its next regular pick: 0 to
  15 real seconds after stage 22, or at a whole game-hour change if that comes first.
- A horse still on its Patrol2 path changes only when it reaches the last marker. Its tree-end pick
  then takes Patrol3 at once.

Both horses end Patrol2 at `000BB976`. Horse 2 finishes Patrol2 as soon as its centre reaches the
line through that marker, even beside cart 1's horse. It waits only while bodies keep its centre
short of that line, and horse 1 leaves only at its own timer pick. The stage 20 fragment asked
both horses to pick, so their timers started together, but a timer starts again whenever a
Patrol2 tree ends, so the two drift apart. Two horses that both stand at their ends switch up
to 15 real seconds apart. A horse pushing against a cart that blocks its end switches only
after that cart moves on.

## The gate triggers

The gate triggers are thin trigger boxes across the road. Each runs the script
`defaultSetStageTRIGSpecificActor`. When an actor enters whose base is exactly the box's trigger
actor, and the prerequisite stage is done, the script sets the stage once and disables the box.

The script checks the prerequisite stage only at the moment of the enter, and never again. If
the stage is not done yet, the box stays waiting, and only a new enter can fire it: the actor must
leave and come back. Each box is an oriented box on layer 22, tested against each actor's own body
([the game's test](trigger-volumes.md#the-games-test)). A ridden horse and its rider both enter.
The rider's enter does nothing, because the rider's base is not the trigger actor.

| Trigger | Where | Length across the road | Sets stage | Needs stage |
| --- | --- | --- | --- | --- |
| `00084058` | x 21457 | 1,350 | 20 | 15 |
| `000C1F80` | x 20372 | 530 | 22 | 15 |
| `000AA79E` | (20071, -79438, 8684) | 1,450 | 25 | 20 |
| `000AA79D` | (19617, -80097) | 1,300 | 26 | 20 |

For example, `000AA79E` has half extents of 55 by 725 by 199 units and a turn of 0.0146 radians,
so it is a wall about 1,450 units long that runs north and south across the road at x 20071.

The trigger actor of every gate box is the base `MQ101Horse`. That is the base of General Tullius's
and Hadvar's horses, not of the cart horses. So the cart horses can never set stages 20, 22, 25, or
26. The riders' horses must ride through the boxes. Tullius's package `MQ101TulliusPatrol3` (stage
20 or later) runs `000F7B4F` (x 21302), `000F7B50` (x 20930), `000F7B51` (x 20312), and
`000F7B4E` (19995, -79306), then to `MQ101TulliusToElenwenMarker`. That path crosses x 20372 and
x 20071, so Tullius's horse can set stages 22 and 25. Hadvar's route was not traced.

```mermaid
sequenceDiagram
    participant T as Tullius's horse
    participant G as Gate trigger boxes
    participant Q as MQ101
    participant C as Cart horses
    Q->>C: stage 20: Patrol2, both carts to 000BB976
    T->>G: rides through x 20372
    G->>Q: set stage 22
    Q->>C: Patrol3, both carts to 000BB97B
    T->>G: rides through x 20071
    G->>Q: set stage 25
    Note over Q: closes NorthGate, starts IntoTorriScene
```

## Stage fragments

The quest fragment script `QF_MQ101_0003372B` does this at each stage:

| Stage | What it does |
| --- | --- |
| 20 | Opens `EastGate`, changes the music, and asks `CartHorse1`, `CartHorse2`, and Hadvar to pick their packages again on their next AI update |
| 22 | Enables a crowd sound marker |
| 25 | Closes `NorthGate`, sets its lock level to 5, and starts `IntoTorriScene` |
| 26 | Closes `EastGate` and sets its lock level to 5 |

Stage 25 changes no cart package. The carts drive on toward `000BB97B` from stage 22, before and
after stage 25 alike, until stage 30 picks Patrol4.

## Tullius at the gate

General Tullius rides ahead of the carts. His hold package `MQ101TulliusHoldPosition` (`MQQuickstart`
equal to 0 and `MQ101` below stage 20) keeps him within 50 units of `00046796`, at the start of the
ride. His patrol `MQ101TulliusPatrol1` (stage 15 up to 20) then rides the carts' road and ends at
`000F7B4C` (21519, -79370), inside the stage 20 box, so his own horse sets stage 20 and stands
there, on the carts' line. The marker is at z 8688, and the box runs from z 8667 to 9015, so the
horse stands inside the box about 70 units from its middle, within its 96-unit half width. It uses
the template `PatrolStaticPathing` at fast walk, with flags
`0x200C`: Must Complete, Maintain Speed At Goal, and Preferred Speed. It starts at `000B9DF7` with
radius 50. Its inputs are Repeatable false, Start At Nearest false, Ride Horse true, and Static
Pathing true. The game reads the inputs by their place, 0 to 5, and the last one picks static
pathing.

From stage 20 his patrol `MQ101TulliusPatrol3` holds instead. The stage 20 fragment does not ask
Tullius to pick, and a stage change alone makes no actor pick
([package schedules](package-schedules.md#when-to-pick-again)). So Tullius changes to his patrol at
his next regular pick: 0 to 15 real seconds after stage 20, or at the next whole game-hour change.
The cart horses change on their next AI update.

The order holds because actor bodies block each other. Each actor's character body collides with
every other character body, so the first cart horse cannot drive through Tullius's standing horse,
and the cart's own bodies collide with actors too. The cart horse's static patrol makes no zone
round a standing actor, has no blocked limit, and never fails
([static-pathing patrols](static-pathing-patrols.md)). On the road at the gate the cart horse pushes
behind Tullius until his patrol rides him on toward the stage 22 box.
Nothing makes the cart horse wait on purpose.

| Package | Flags | Speed | Other inputs |
| --- | --- | --- | --- |
| `MQ101TulliusPatrol3` | Preferred speed, and bit `0x1000` | Walk | Ride Horse If Possible and Static Pathing on |
| `MQ101CartHorse1Patrol2` and the other cart patrols | Must Complete, Maintain Speed At Goal, Preferred Speed, Ignore Combat | Walk | Static Pathing on |

The rider's package drives a ridden horse. With static pathing on, the horse follows the static
curve ([following the curve](static-pathing-patrols.md#following-the-curve)) with its own long body
([character shapes](character-shapes.md#long-bodies)). The static branch never reads Ride Horse.

In OpenSky, as in the game, actor bodies are solid to every walker
([navigation](navigation.md#blocked-walks)). A horse that tows a cart does not meet the actors on or
pulling the same carts. It does not wait behind a body or plan a path round it: it walks on into
the body, and its push moves the actor away at a quarter of the horse's speed
([character contacts](character-contacts.md)). It never gives up its path because of actors.
At the unloading point this matters: the Imperial captain and Hadvar can stand on cart 2's
last stretch. A horse that waited for them would never end Patrol5, so stage 39 would never be
set and `MQ101Scene3` would hold at "Wait for cart 2 to stop".

## The player's view

The quest's stage fragments set up the player's camera for the ride
([camera on a vehicle](vehicle-camera.md)):

| Fragment | What it does to the view |
| --- | --- |
| `Fragment_4` | Sets `SittingAngleLimit` to 2.618 (150 degrees) and disables camera switching |
| `Fragment_209` | Disables looking before the riders get out |
| `Fragment_227` | Sets `SittingAngleLimit` back to 0, and enables movement and looking |

The game drops player input while a fade overlay is open, except while the player has a vehicle
link. So the player can look around during the fade in of the titles. The link lets all player
control input pass, so the player could also move and act when no other disable applies. Menu
keys and hotkeys stay blocked for the whole fade ([camera on a vehicle](vehicle-camera.md#looking-around-while-seated)).

## Titles and the road

The opening titles ([main menu](main-menu.md#new-game)) end at a fixed place on the cart's road.
These times come from a new game in the reference game. The bridge's state was read four times a
second, and no command was sent:

| Seconds after the titles open | Event | Road distance from the start |
| --- | --- | --- |
| -0.25 | The loading menu closes at (22,500, -94,863) | 0 |
| 0 | `TitleSequence Menu` opens | 0 |
| about 1.5 | The cart is moving, at about 168 units a second | 159 |
| 29.4 | `Fader Menu` closes: the 14 s of black and the 15 s fade in are done | 4,165 |
| 37.0 to 37.7 | `TitleSequence Menu` closes, near (22,030, -89,795) | 5,340 to 5,453 |

The script's waits add up to 36 s, and the game takes 1.0 to 1.7 s more. OpenSky
closes the titles 36 s after they open, about 350 units further along the road. A frozen world
does not show this timing: `tfc 1` stops the cart and the script timers, and a message box
pauses both.

## The birds on the road

The only birds near the road are one flock, `dunCGBirdFleeTriggerREF` (`00109126`), at (18906,
-88352, 11100). Its base is the activator `FXBirdFlockFleePineACT` with the mesh
`Effects\FXBirdFlockFleePine.nif`. Its enable parent `000AD3AE` is set to opposite and starts
disabled, so the flock is there from the start.

The reference's base script `FXBirdFleeSCRIPT` is marked removed, so only `dunCGFXBirdFleeSCRIPT`
runs, with `myActor` set to cart horse 2 (`MQ101Cart2HorseREF`, `000BB971`):

```mermaid
stateDiagram-v2
    [*] --> Perched: cell attaches, loop sound AMBBirdTreeLP
    Perched --> Flying: cart horse 2 enters the mesh's trigger box
    Flying --> Perched: text key end at 6.667 s
    note right of Flying
        PlayAnimation PlayAnim01, sound AMBBirdTreeFlyAway,
        loop sound stops 0.5 s later, never fires again
    end note
```

The mesh's own trigger box is on layer 12, with half extents of about 1759 by 1703 by 2781 units,
and its middle 2293 units above the reference. The mesh names the graph
`GenericBehaviors\IdlePlayIdle.hkx`:

| Graph state | Sequence | Time | Cycle | Frequency |
| --- | --- | --- | --- | --- |
| Idle | `AnimIdle` | 0 to 0.033 s | clamp | 1.0 |
| After `PlayAnim01` | `AnimPlay` | 0 to 6.667 s | clamp | 1.0 |

So the birds hold still until cart horse 2 arrives, then fly once. The game advances the graph
once per frame, by the world frame time times the target time multiplier (and a kill-camera factor
while that camera runs), and plays `AnimPlay` in the graph's seconds at the sequence's frequency,
with no script speed. The world frame time is the smoothed real frame time, capped at 1/6 s, and 0
while paused. When the graph attaches, the game turns the mesh's controller manager off and stops
its sequences, so only the graph's sequence generator plays `AnimPlay`, and never twice in a frame.
The 12 baked birds each fly 13,700 to 15,700 units in the 6.67 s, which is 2,060 to 2,350 units a
second on average and up to about 4,000 to 5,000 in single frames. They end about 7,800 units
away along the mesh's +Y axis. The flight is fast in the game too, but it plays only once.
