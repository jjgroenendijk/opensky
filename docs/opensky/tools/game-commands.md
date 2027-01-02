---
type: Tool
title: openskycli game commands
description: Every command, input action, state read, debug command, and event kind that
  openskycli game sends to the running app, with its options.
tags: [tool, cli, agent-control, reference]
---

# openskycli game commands

`openskycli game <command>` drives the running app over its agent control socket
([agent control](agent-control.md)). This page lists what the app answers. The
[CLI page](cli.md) lists the other `openskycli` commands, and the
[reference game](reference-game.md) page lists the `reference` commands.

## Calling a command

Every call has this shape:

```sh
openskycli game <command> [--text] [--socket <path>] [--reply-timeout <s>] [--record <file>]
```

| Option | Does |
| --- | --- |
| `--text` | Prints `path: value` lines instead of JSON |
| `--socket <path>` | Talks to the app on this socket instead of the default one |
| `--reply-timeout <s>` | Seconds a command may wait for its reply |
| `--record <file>` | Records each request and reply in a JSONL script that `game run` replays ([scripts](#scripts)) |

| Exit code | Means |
| --- | --- |
| 0 | `ok` is true |
| 1 | The game answered with an error, or no app serves the socket |
| 2 | Usage error: an unknown command or option, or a bad value. Nothing was sent |

`openskycli game help` lists every command. `openskycli game help <command>` or
`openskycli game <command> --help` shows one with its options. Both read the app's own
catalog and work without the app. A switch is `--x` or `--no-x` and takes no value. A
reference that a command acts on is a positional word, such as `debug kill <ref>`.

A `<ref>` is `player`, `target` (the reference under the crosshair), or the hex FormID of a
loaded reference.

## Session

| Command | Does |
| --- | --- |
| `launch [--title] [--hidden] [--survival-mode on\|off\|ask] [--app <path>] [--wait <s>]` | Opens the app with the server on, or attaches to the running one, and waits for `worldReady`, 180 s by default. An app still closing after `game quit` is waited out first, then a new one opens. `--app` defaults to the build of this checkout. `--hidden` keeps the window off the screen and the app out of the Dock, as a hidden benchmark run does. `--title` opens on the main menu, as the launcher's Play button does, and waits for `titleMenuOpen` instead, because the main menu loads no world. Without `--title`, the world opens in the fly camera, the developer view, where no player is simulated: the walk, the player's graphs, and the draw key run only after `input press cameraMode`, a new game, or a load. `state player` `movementMode` names the camera. A new game or a load switches to walk when its cover lifts, and the player's graphs step from the first frame after the loading menu closes. A press made while the loading menu is open does nothing. `--survival-mode` answers the Survival Mode prompt ahead of time; the default `off` means the prompt never stops a session |
| `attach` | Connects to the running app and prints the hello line: protocol version, data root, `worldReady` |
| `status` | Running, data root, frame, paused |
| `catalog` | Every command this app answers, with its arguments. The CLI parses against it |
| `run <script.jsonl>` | Runs a JSONL script and stops at the first failed line ([scripts](#scripts)) |
| `quit` | Quits the app after the reply |
| `screenshot [--out <png>] [--offscreen] [--size WxH] [--world-only]` | The window's next presented frame, debug view included. `--offscreen`, `--size` (16 to 8192 a side), or `--world-only` (no interface) render a second frame instead. `--out` takes an absolute path |

To look at one record, reference, mesh, or cell without the game window, use
`openskycli preview` ([preview render](preview-render.md)).

## Time

| Command | Does |
| --- | --- |
| `time pause` | Stops the clock. The game moves only when stepped |
| `time resume` | Starts the clock again |
| `time step [n] [--seconds <s>] [--no-draw]` | Pauses first, then runs `n` frames, 1 to 100000 (default 1). A frame is 1/60 s unless `--seconds` sets it, up to 0.1. `--no-draw` runs them without drawing, as fast as the simulation allows ([no-draw steps](agent-control.md#no-draw-steps)) |
| `time scale <x>` | Runs the clock at `x` times its speed, 0 to 16, while running |

## Input

| Command | Does |
| --- | --- |
| `input press <action>` | Presses an action. A held action stays down until `input release`. `input press activate` and a menu direction such as `menuDown` are a tap: down and up in one frame |
| `input release <action>` | Releases a held action |
| `input hold <action> --frames <n>` or `--seconds <s>` | Holds an action while the game steps, then releases it: 1 to 100000 frames, or up to 600 s. Only for held actions, the menu directions, and `activate`. A held menu direction repeats as a held key does. Hold `activate` on a follower for command mode |
| `input look --dx <deg> --dy <deg>` | Turns the view. A positive `dx` turns right, a positive `dy` looks up. Over the open world map it turns the map camera |
| `input walk --ref <ref>` or `--pos <x,y,z>` `[--radius <units>] [--seconds <s>]` | Walks the player there with turn and forward input, and replies on arrival ([walking](#walking)). Default radius 96, default limit 120 s |
| `input select <label>` | Moves the open menu's selection to the row with that label. In a message box it picks the button, as a click does (`picked`), because its buttons take no key without a gamepad |
| `input point --x <0..1> --y <0..1>` | Moves the cursor over the open menu. The values are fractions of the game view, from the top left |
| `input click --x <0..1> --y <0..1>` | Clicks the open menu there |
| `input scroll <steps>` | Turns the mouse wheel by -20 to 20 steps; positive zooms in. Over the open map it zooms the map ([local map](../ui/local-map.md)); outside a menu it zooms the third-person camera, and from first person a step out goes to third person ([Toggle POV](../../skyrim/camera/player-camera.md#toggle-pov-and-the-mouse-wheel)). `state player` shows `pointOfView.zoom` |
| `input text <text>` | Types into the open menu that takes text, such as the race menu's name row after `menuAccept` on it |
| `input key <key>` | Presses and releases one keyboard key, by its shown name (`Space`, `E`) or scan code (`0x39`, `57`), on the path a key in the window takes. On the Controls page, while it waits for a key, the key becomes the row's binding (`bound`). In the race menu's name field it types its character (`typed`). Otherwise it fires the bound `action`, or nothing (`null`) |

| Action | Does |
| --- | --- |
| `forward`, `back`, `left`, `right` | Held. Moves. In a menu, `forward` and `back` move the selection like the arrow keys |
| `up`, `down` | Held. The camera's up and down move keys |
| `run`, `sprint` | Held. Movement speed |
| `sneak`, `jump` | Fires once on press |
| `autoMove`, `toggleAlwaysRun` | Flips Auto-Move or always run, as C and Caps Lock do |
| `tweenMenu`, `favorites` | Opens the Tween menu or the favourites menu |
| `activate` | Uses the reference under the crosshair |
| `attack`, `block`, `shout` | Held. Combat |
| `readyWeapon` | Draws or sheathes the weapon |
| `cameraMode` | Toggle POV: a press is a tap, which switches first and third person; `input hold` keeps it down for the hold rules |
| `journal`, `inventory`, `magic`, `skills`, `map`, `wait` | Opens that menu. `map` opens the local map inside an interior, else the world map |
| `placeMarker` | On the open world map, places, moves, or removes the custom marker at the map centre, as P does. A question it asks is a message box |
| `localMap`, `mapJournal`, `mapPlayerPosition` | On the open map: switches between the world map and the local map (L), closes the map and opens the journal (J), or puts the view back on the player (E) |
| `hotkey1` to `hotkey8` | Uses the favourite in that slot |
| `quicksave`, `quickload` | Saves or loads the quick save |
| `pause` | Opens the System menu after an autosave |
| `menuUp`, `menuDown`, `menuLeft`, `menuRight`, `menuAccept`, `menuCancel` | Moves in, accepts, or leaves the open menu |

### Walking

`input walk` plans a route on the loaded navmesh, the same search an NPC uses
([navigation](../ai/navigation.md#search)). It then gives the input a person gives: it
turns the view towards the next point and holds `forward` while that point is within 60 degrees
of straight ahead. Farther off, it turns on the spot first. A point closer than 48 units counts
as passed. The walk arrives when the feet are within the radius of the goal and within 128
units of its height.

So the player meets everything a walking person meets: trigger boxes, doors that block, and
actors in the way. A reference goal is the actor's feet, or else the reference's placement.
The route does not take load doors; walk to the door and activate it.

- With no navmesh route, the walk goes in a straight line. The reply's `onNavmesh` is false.
- A walk that gets no closer than 16 units in 3 s is blocked, often by an actor, because the
  player does not push actors ([character contacts](../physics/character-contacts.md)). It
  holds `forward` and a strafe key for 0.6 s, left first and then right, and plans its route
  again. After four such steps it fails with `failed` and the feet where it stuck.
- The game must run: a paused game fails with `notReady`.

## State

| Command | Gives |
| --- | --- |
| `state player` | The position, whether a vehicle or furniture holds the player (`seated`), the `pointOfView` (`keyHeld`, the third-person `zoom` from -0.2 to 1, its `targetZoom`, the camera's `offset` right, forward, and up from its [orbit point](../camera/player-camera.md#third-person-framing), the `targetOffset` it glides to on foot, and the `freeTurn` of the camera around a player that stands still, `yawDegrees` positive to the right and `pitchDegrees`), the `riderLookLimits` on a mount (`downDegrees` and `upDegrees`, null on foot; a horse rider looks 90 degrees down unless the weapon is out), the `seatedLook` (`yawDegrees` from the seat's facing, positive to the right, `lookPitchDegrees`, the `yawLimitDegrees` in force or null off a cart seat, `cartView`, and `pitchBlending` while `ZeroOutCameraPitch` levels the view, [camera on a vehicle](../../skyrim/camera/vehicle-camera.md#looking-around-while-seated)), cell, exterior `worldspace`, the current `weather` editor ID, the `weatherBlend` the frame draws (each weather and its `weight`, two while a fade runs), and the player `level`. The beast `form` (`none`, `werewolf`, `vampireLord`, or `otherBeast`) and the race `behaviorProject` the body runs, null for the male character graphs (a female player shows `defaultfemale.hkx`), with `behaviorProjectFailure` when that project did not load. `melee`: the swing's `attackPhase`, `attackState` (the `GetAttackState` code, 4 inside a combo window after contact), `chainWindowOpen`, `drawState` (`sheathed`, `drawing`, `drawn`, or `sheathing`), and `swingID`. Under `graph`: `clipSets` (the clip sets it keeps loaded, as in `state actors`), `drunk`, `iState`, and `perkState`, the perk state the graph tags (`NPCBowDrawnQuickShot` or `NPCBlockingShieldCharge`) or null. The owned `perks` and known `spells` by editor ID, abilities such as `Rested` included, and the `diseases` the player has, by name. `cloak`: `running`, `suspended` while its conditions fail (Shield Charge outside a charge), or `none`. `firstPerson`: whether the arms graph and rig are attached and drawn, the failure reason, the arm model count, the arm model paths (`models`), and the bones the last pose reached. `staff`: the right-hand staff's `item`, `enchantment`, `charge`, and `capacity`, or null. `casting`: under `hands`, the `left` and `right` hand's cast `phase` (`idle`, `charging`, `ready`, or `concentrating`), the `spell` it casts and the `readied` spell by editor ID, whether the cast button reached the caster (`pressed`), whether a press made while sheathed holds the hand (`heldBySheathedPress`), and `wantsCast`, what the graph hears as `bWantCast`; `cues` is the casting cue line, which ends with the last graph event a cast raised; null before the caster loads. `bowZoom`: `zoomed`, the `weight` of the zoom layer, the `timeScale` while zoomed, `fovYDegrees`, and `staminaPauseSeconds` left on the stamina regeneration pause. `dialogueTurn`: how far the first-person turn to a conversation's speaker has come, 0 to 1, or null, and `dialogueAim`, the world point it turns to, or null ([dialogue camera](../camera/dialogue.md)). `healthCues`: the `heartbeat` playing (`slow`, `fast`, or null), `pulseEnabled`, `pulsing`, `pulseCount` and `lastPulseStrength` of the screen pulses, and `modifierFound`, whether the low-health image space modifier resolved ([low health](../rendering/image-space.md#low-health)). `walk`: the capsule `feet`, `grounded`, `swimming`, `walksOnWater` (the player's `WaterWalking` is not 0), `eyeHeight`, the eye above the drawn feet, `eyeSpringOffset`, how far the [first-person spring](../camera/player-camera.md) holds the eye from `Camera1st`, `verticalVelocity`, the `groundNormal` it stands on, the `stepSupport` height, `heldAtEdge`, `unresolvedPenetration`, the `characterPush` velocity another character's controller gives the player while it lasts, or null ([character contacts](../physics/character-contacts.md)), and the terrain `height` and `normal` under the feet and 24 units ahead along the view (`terrain`, `terrainAhead`) ([ground and water contact](../physics/ground-and-water-contact.md)). `voice`: the shout being spoken (`spell`, `words`, `seconds`), the voice `recovery` left and the full `recoveryLength`, the seconds the `breath` of a concentration shout has lasted or null, and the voice power `lines` of the last shout, or null ([shouts](../magic/shouts.md)). `weatherEvents`: the weather `sounds` with their volumes, `thunderStrikes` and `lastThunder`, the lightning `flash` share, the weather `visualEffects` shown, and the count of loaded `skyStatics` ([weather events](../sky/weather-events.md)). |
| `state target` | The reference under the crosshair. `action`: the verb the HUD prompt shows, such as `Sit`. `theft`: whether taking it now is theft. `place`: the name of the place it is in, by the [region map names](../../skyrim/formats/weather.md#regn). `rayHit`: the nearest collision the view ray met, with its `ref`, `base`, `distance`, and whether it is `usable`, also when nothing is targeted |
| `state actors [--radius <units>] [--detailed <count>]` | Each loaded actor near the player, within 4096 units by default, nearest first. Every row has `ref`, `name`, `position`, `distance`, `dead`, `hostility`, `combat`, `target` (its combat target: `player`, the target's reference, or null), `startedFight` (whether it carries the mark of having started its fight, [combat](../../skyrim/combat/loop.md#started-the-fight)), `aggro`, `weapon` (the draw state: `sheathed`, `drawing`, `drawn`, or `sheathing`), and `detects`. Only the nearest 8 actors, or `--detailed` of them, get the other fields, so the reply fits in one line with a town loaded; `detailed` at the top level counts them. Its `height`: its own height times its race's height, which scales its model, speeds, and collision shape. Its `aggro` zone while it warns the player by its aggro radius: `warn`, `warnOrAttack`, or `attack`. Its `detection` of the player, when the pair is tracked: the combat `state` (`unaware`, `suspicious`, or `detected`), the detection `value` (above 0 is detected, 0 is a noticed sound, and -1000 is a pair that no check judged yet), the `sound` and `sight` terms, the player's live `soundEvent` (`level` and `age`, or null), whether it has a `lineOfSight`, the `sightPoint` that line hit (`middle`, `upper`, `lower`, or null), and whether the player is `inViewCone`. Its `social` terms toward the player ([hostility](../ai/hostility.md)): the `reaction`, its `aggression`, a stored `override`, its `factions`, and the `playerFactions`. Its `leveled` roll: the `LVLN` `hops` (list and chosen entry), the `playerLevel` it rolls at, whether that level is `frozen`, the `encounterLevel`, and the `difficulty`. Its behaviour `graph`: `status` (`running`, `loading`, `failed: <reason>`, or `waiting for playback`), `project`, `activeStates`, `waitingForClip`, `hasPose`, `steps`, `rate`, `recentEvents`, `unresolvedClips`, `clipSets` (the clip sets it keeps loaded, by use: `base`, `weapon`, `nextWeapon` while a weapon change waits, `idle`, `furniture`, and `turn`), `clipsLoaded`, `clipsMissed`, `drunk`, `iState`, `iStateTag` (the value the graph's state tagging generators publish), `iGetUpType` (the get-up kind, 1 on land and 2 in water, once a get-up wrote it), `iRightHandType`, `iLeftHandType`, `iRightHandEquipped`, `iLeftHandEquipped`, and `iMagicEquipped` (the hand values its weapon draw wrote, [drawn hands](../animation/actor-state-graph.md#drawn-hands)), and `bodyWeight` (`weapAdj` and the body-weight layer weights the graph derives from it). Also `soundLoops`, the breath and movement loops it plays ([creature sounds](../audio/actor-sounds.md)), `skinDecals`, the bone each mark on it rides or `feet` ([skin decals](../rendering/decals.md#skin-decals)), `constraints`, `ragdoll` (null, or each ragdoll body's `bone` and world `position` while the body is a ragdoll), `eyeTexture`, `combatStyle` (the style `debug combatstyle` set, or null), `lagBones` (each lag bone of a creature skeleton and how far, in units, it trails its rest), `bands`: the [update band](../core/update-bands.md) at its camera `distance` and the band its `movement` and `perception` use, and `severed`: null while the head is on, else the cut `node`, the head's `headPosition`, `headResting` once its body sleeps, and `headDrawn` while the scene draws it. `breath`: null while the actor is dry, else its breath `seconds` left, its `underWaterSeconds` of the current stay under water, and whether it is `surfacing` ([other water reactions](../../skyrim/world/walk-mode.md#other-water-reactions)). `storedPose`: null, or the record's `startsDead` flag, its `rootRotation` (`XRGB`), and each `XRGD` entry's `part`, `position`, and `rotation` ([placed references](../../skyrim/formats/placed-references.md#how-the-game-uses-the-reference-extras)). A rider or cart passenger has no graph until it gets off. `voice`: the shout being spoken (`spell`, `words`, `seconds`), the voice `recovery` left and the full `recoveryLength`, the seconds the `breath` of a concentration shout has lasted or null, and the voice power `lines` of the last shout, or null ([shouts](../magic/shouts.md))., and the character `controller`: `proxy` for a race with `DATA` flag `0x1000000`, else `rigidBody` |
| `state menu` | The open menus and the selected rows. `hud`: whether the HUD movie is `loaded`, `cartMode`, `underTitle` (hidden under the title screen), the `helpMessage` text on screen, and the `modes` stack the movie holds, bottom first, such as `["StealthMode", "CartMode"]`, and `sneakEye`, how open the sneak eye is from 0 to 100, or null while it does not show. `alert` is true while the HUD shows its red look for a bad cast place. `compassMarkers`: each marker of the compass in order, with its `kind` (`quest`, `questDoor`, `location`, `undiscovered`, `enemy`, or `playerSet`), its map `icon` type, its `heading` in degrees, and its `alpha` and `scale` in percent. `floatingMarkers`: the floating quest markers, with their `x` and `y` in the movie's pixels, their `alpha`, and `isDoor`. On the dialogue menu, `dialogue`: the `subtitle` being said, `unresolvedConditions`, the condition calls the evaluator could not answer, and `rejected`, up to 64 topics that offered nothing to this speaker, each with its distinct `reasons` phrases and how many responses gave each (`conditions failed ×3`), such as `conditions failed` or `blocked by branch 0267ED`. A failed condition list also names each condition the evaluator could not answer. Topics only a link reaches, and topics of quests that are not running, are left out ([dialogue](../dialogue/runtime.md#the-trace)). On the crafting menu, the rows of the shown tab and `crafting`: the `tab` title and the `result` of the last action, such as the uses the enchanting slider gives, `movieLoaded` and `movieError` for the menu movie, and `skill`, what the skill bar was given, such as `Enchanting 15, 40%`. On the skills menu, `skills`: the `page` (`Closing` while `CameraOutro` plays), the stats `movie`, `levelUpMovie`, `skyEnabled`, and the `sky` line with its draw count, turn, and view (`ring`, `moving`, `tree view`, or `closing`). While a 3D book shows, `bookModel`: the `model` path, the `phase` (`loading`, `opening`, `open`, `closing`, or `failed`), `note`, `flipping`, `lastPageDrawn`, `posedBones`, `graphState`, and `failure` ([books](../ui/books.md#in-opensky)). While the race menu is open, `raceMenu.headLook`: the head look's left-right and up-down values, -1 to 1 ([race menu](../ui/race-menu.md)), and `raceMenu.doneStep`: `question` while Done's message box is up, `name` while the name field waits ([Done](../ui/race-menu-done.md)). On the system menu, `systemPage` (`main`, `help`, `installedContent`, and more) and `topic`, the title of the open Help or Installed Content topic. On the Controls page, `controls`: `waitingForKey`, and `bindings`, one `action` and its `key` (null when unbound) per row the page lists. On the title menu, `credits`, the movie's `titleState` (`Main`, or the question state while New or Continue asks first), and `titleResult`, such as `Asked: Start a new game?`. Also `loading`, `bink`, `titles`, and `movie` (see the `debug` commands that set them). `map`: the open map's `mode` (`world`, `local`, or null), the `selected` marker, `lastResult`, the custom `playerMarker` in the map's worldspace, `compassPlayerMarker`, the x and y the HUD compass points at, `hidesDistantWater`, true while the world map of a small world hides the distant water, `showsWorldMapSky`, true while the world map camera forces the World Map Weather and hides the sun and tree LOD, `focus`, the x and y the world map camera was placed for, `worldView`, that camera's `height`, the smoothed `ground` height in it, its `zoom` value, and its `yaw` and `pitch` in degrees, `lodWorld` and `lodBlocks`, the world whose map LOD draws and its block count once built, `cloudModel`, `cloudsLoaded`, and `cloudSeconds`, the map's cloud model, whether it is loaded, and the time of its animations, and `localView`, the local map's `centre`, `width`, `zoom` (0 to 1), `northDegrees`, its turn clockwise, and `doors`, the names of the doors it marks |
| `state quest <editorID>` | The quest's stage, objectives, and each reference alias with the reference that fills it, or null |
| `state av <name> [--ref <ref>]` | One actor value of an actor (default `player`): base, current, and modifiers |
| `state global <editorID>` | A global variable's value |
| `state condition <function> [--ref <ref>] [--param <value>] [--param2 <value>] [--target <ref>]` | Runs one condition function, by its Creation Kit name, on a loaded reference (the player by default) against the live condition context that AI packages and dialogue read. `--param2` is the second parameter, such as the axis of `GetRelativeAngle` (88, 89, or 90 for X, Y, or Z). `--target` is the other reference, which a function with no reference parameter reads. A FormID parameter is hex, or `player` for the player; a loaded actor it names is found too. Any other parameter is a whole number. Answers `value`, or `failure` when the function cannot answer |
| `state scenes` | Each playing scene with its quest, its current phase, and the phase's name |
| `state story` | The story-manager events: `fired`, the count of each event code this session, and `recent`, the newest 16 events, oldest first, each with its `event` code and its data `r1`, `r2`, `f1`, `l1`, `q1`, `v1`, and `v2`; and `rejected`, the newest 16 quests a walk tried and did not start, each with its `event`, `quest`, and `reason`, such as `conditionsFailed` or `startFailed` with the error ([story manager](../quests/story-manager.md)) |
| `state social` | NPC social behaviour: each random `conversations` entry with its `speaker`, `partner`, `phase` (`waitingForAnswer`, `approaching`, `talking`), and `startedAt`; the fight `watchers` with their `threats`, `commentTimer`, and whether each `backsOff`; the body `finders` with their `body`; `bodyChecks`, the time each body was last checked; the `socialTimers` left; the `recentPartners`; each actor's default `lookTargets`; the `sent` count of `ADIA`, `AHEL`, and `DEAD` ([random conversations](../dialogue/random-conversations.md)); `emotions`, the emotion value each speaking face shows now ([face morphs](../../skyrim/actors/face-morphs.md#emotion-while-speaking)); `dialogueMode`, the seconds each actor still counts as in conversation with the player ([dialogue mode](../dialogue/mode.md)); `combatGroups`, each combat group with its `members`, its `targets`, and its `search` or null: the `points` with their `secondsLeft`, the `centre` and `radius` of the area, how many `triangles` the map has and how many are seen (`seenTriangles`), the `doors` looked behind, and what each member does (`tasks`) ([the search](../combat/search.md)), and its `escapes`, what each member that flees or hides does ([the flight](../combat/flight.md)); and `detection`, each combat group's record of its target: `alert`, `combat`, or `lost` ([combat detection dialogue](../combat/detection-dialogue.md)) |
| `state stats` | The journal's misc stats counted so far, as `stats`: each stat's name and value. A stat still at 0 is left out. `favorites`: the name each "Favorite" stat shows, by stat name; one with no use yet is left out ([general stats](../progression/statistics.md)) |
| `state scripts [<ref or quest editorID>]` | The script queue, the waits, the newest events, `triggerEdges` (the newest trigger volume enters and leaves, each with the volume, its FormID, and the actor), the newest fault, the missing natives, and `noneReceiverCalls`, the method calls on `None` since load, and `translations`: each running `TranslateTo` move, or one a save kept that waits for its cell, with its `ref`, `start`, `target`, `speed`, and `progress` on the curve from 0 to 1. With a reference or quest, also the scripts on it with their state and variables, and the `waits` they are in: the script, the native (`Utility.Wait`, `ObjectReference.PlayAnimationAndWait`), and what wakes it |
| `state packages <ref>` | The actor's package, its procedure, the procedure machine's state and patrol point, each running procedure with the actor it watches (`running`), the mover's state with the waypoint it walks to (`moverNext`) and the end of its path (`moverTarget`), how often its walk was started and stopped (`moverCommands`), its newest walk step (`moverStep`: the move it asked for, how far the feet moved, and what held the walk), how it steers round other actors (`moverSteering`: `zones`, or `velocityObstacles` with the heading it took or `on path`, and the seconds it waited), how often its path failed at one spot, with the point it waits to move to (`moverFailures`), the outcome of its last start-moving check (`moverStartMove`: `played` and the idle's event, `no clips`, `none of <n> fits`, `no clip set for` or `graph refused` and the event), the same for the turn at the end of its walk or on the spot (`moverEndMove`, which also reads `chose` and the event on the way), `angles`, the actor's stored `lookPitch`, `angleY`, and `heading`, and its ground tilt `tiltPitch` and `tiltRoll` apart from them, in degrees ([actor tilt](../actors/actor-tilt.md)), the movement type with its walk and run speeds after height, `speedMult`, and the worn weight `runShare`, and the collision shape (`movement`), the vehicle links, and `offscreen`, the last update while no loaded cell held the actor: `stays`, `placed`, `walks`, or `flies`, its package, cell, worldspace, and game hour ([actors outside the loaded area](../actors/unloaded-actors.md)) |
| `state furniture [<ref>]` | For an actor (default `player`): its `sitState` (the `GetSitState` value), its `collision` (body `layer`, `group`, `keyframed`, and `controllerCollides`, which change while it sits or rides), furniture, marker, entry side, `position`, `sittingRotation`, `leaving` while an exit clip carries it out, and its `idle`: the chosen clip, a failure, its seconds, `rootMotion`, and `saved`, the idle a save made now would keep, which a load plays again. For a piece of furniture: the record's `rules`, and each marker with its type, whether `MNAM` turns it on, its entry sides, its `position` and floor-level `root`, its holder, and `inUse` |
| `state objects [<ref>]` | Each running object behaviour graph, such as a trap's or a door's: its project, innermost active `state`, every active state in `states`, `waitingForClip` while a clip it reached still loads, events, and `particles`: each particle `system` of its mesh with its live `count`, shader `opacity`, and the `centre` of its live particles. Without a reference, also `attached`: each attached reference (`XATR`) its parent's node carries this frame, with its `parent`, the move's `offset`, and its `rotationDegrees`. With a reference, also `bones`: each bone's `position` in the object's own space and its `rotationDegrees` there, so two reads a few frames apart show a blade swing |
| `state effects [<ref>]` | Each running actor sub-graph: `effect`, `armorAddon`, or `weapon`, `actor` (null for an effect at a `point`), `name`, `project`, `state`, `lastEvent`, `eventsTaken`, and `sequences`, the NIF sequences the graph played. With a reference, only that actor's sub-graphs. `visuals`: each live visual effect, with its `name`, `anchor` (such as `weapon of player`), `cause` (such as `enchantment` or `spellHit`), `secondsLeft` (null for one that lasts), and `particles`: the effect's `origin` and the `live` particle `count` of each particle `system`, or null while none are drawn. `worldDecals`: the count of decals placed in the world, such as blood on the ground |
| `state nodes [<ref>]` | The placed meshes that play node controllers. With a reference, each driven node with its `position` and `forward` axis in the mesh, `controllers`, `active`, and `frozen` (stopped by bone LOD) |
| `state flight [<ref>]` | Each actor in the air: `phase`, `state` (the `GetFlyingState` value), `feet`, `speed`, `approaching`, `landingPoint`, `landingRequest` (none, hasty, crash), `landingEvent`, `perched`, `perch`, `grabs` (the target of a grab), and the forced `order`. The ridden flight adds `rider` (`lockedTarget`, `switchedTarget`, `attacking`). With a reference, that actor only, `getIsFlying` included |
| `state collision --pos x,y,z [--radius 128]` | The static collision shapes whose bounds reach within the radius of the point, nearest first: `ref` (the placed reference), `kind` (triangles, convex, box, sphere, capsule), `distance` (to the nearest vertex of a triangle mesh, else to the bounds), `min`, `max`, and `material`. Use it to check what a walk step's `held by` names. `navmeshObstacles` lists each obstacle reference with a body centre within the radius: its `ref`, the navmesh `triangles` it cuts now, and whether it is `moving` ([obstacle references](../../skyrim/formats/navmesh.md#obstacle-references)) |
| `state physics` | The loose rigid bodies: `bodies`, `awake`, `sleeping`, `frozen`, `arrival` (`waiting` or `settled` while bodies settle behind a loading screen), the last fixed step's `lastStep` (`substeps`, `contacts`, and `pairContacts`, the contacts between two bodies), and `awakeBodies`, the 32 fastest awake bodies, each with its `ref`, `position`, and `speed` ([dynamic bodies](../physics/dynamic-bodies.md)) |
| `state paired` | Each paired animation playing: its `idle`, `event`, `killMove`, `partnerTookEvent`, `partnerAtMark` (true once the mover stands on the mark and the held clips play), and the `mover`, the actor that walks to the other's mark ([reaching the mark](../../skyrim/animation/paired-animations.md#reaching-the-mark)); for the `lead` and the `partner` the `ref`, the paired `clips` it played, as prefix, `\|`, and clip, and its generator's `getToMarkTime`. `lastKillMoveMiss` is the last swing that asked for a kill move and started none: its `attacker`, `target`, `action`, `kills` (whether the swing would kill), and each idle the tree tested with its answer |
| `state mount [<ref>]` | With a reference, whether the player can mount that actor (`mountable`) and why not (`refusal`). Without one, the player's mount: `kind`, `phase`, `speed`, `turnRateDegrees`, `stamina` (`current`, `maximum`), `sprintAllowed`, a dragon's `flight`, and the rider's `orders` (`landingRequested`, `lockedTarget`, `lockCandidates` (the actors the lock stored, in the order it takes them), `lockIsToggle` (the "Dragon target lock toggles" setting), `switchedTarget`, `attacking`, `breath`) |
| `state assist` | The combat and AI helper rules: `attackTracks` ([combat assist](../combat/assist.md#in-opensky)), `attackPicks` (each NPC's swing in progress: the `attacker`, the `ATKE` `event` its attack pick chose, `power`, and `knockdown`; [attack data](../combat/attack-data.md)), `closeMoves` (each styled fighter's `current` move, such as `circle`, `surround`, or `strafe`, how many it `started`, and the bearing in degrees of its booked `place`; [combat movement](../combat/movement.md#in-opensky)), `guards` (each styled fighter's raised `block` or `blockAttack`, how many guards it `raised`, and its `bashes`; [combat blocking](../combat/blocking.md)), `magic` (each NPC's chosen spells, shout, and potion: the `place` (`right`, `left`, `voice`, or `potion`), the `spell`, its `use`, such as `attack` or `ward`, and whether it is `casting`; [combat behaviour](../combat/behavior.md#magic-beside-the-machine)), `autoAim`, `magnetism` (the melee magnetism switch, and the target and turn of the last frame that turned the view), `danger` with its `threats` and `watches` ([danger avoidance](../ai/danger-avoidance.md)), `hitReactions` ([hit reactions](../combat/hit-reactions.md#in-opensky)), and `processLevels` ([AI process levels](../ai/ai-process-levels.md#in-opensky)) |
| `state projectiles` | `inFlight` shots, the `stuck` arrows standing in the world and the `bounced` ones lying in it, oldest first, the `hung` projectiles in actors, each with its `actor`, `node`, and `age` in seconds, the `placedRunes` a cell placed, each with its `ref`, `position`, and whether its fuse is `burning`, and the newest `landings`, each with its `outcome`, `position`, `target`, `material`, whether it `stuck` or `bounced`, the `damage` an arrow took off, and for a spell `spellTargets`, `spellEntries`, `spellRefusals`, and `spellMagnitudes`, each hostile entry's magnitude after resistance; `spellLanded` and `spellSkipped` entries, the `spellHealthTaken`, and `spellOutcomes`, what became of each entry: `landed`, `stored`, `unresolved`, `effectConditions`, `entryConditions`, or the reason it was refused; and `lastKillCamCheck`, the last player shot's kill cam release check: its `target`, `enemiesInCombat`, `targetAlive`, `hitKills`, `damage`, `clearLine`, `distance`, `chance`, `roll`, and whether it `plays` ([projectiles](../../skyrim/combat/projectiles.md#pick-up-bounce-and-stick-in-the-game), [kill cam](../../skyrim/camera/kill-cam.md#bow-and-spell-kill-cams-in-the-game)) |
| `state destruction` | The destructible `objects` within 4096 units of the player, each with its `ref`, `healthLeft`, swapped-in `model`, and `damageStage`; the newest `explosions`, each with its `name`, `cause`, `position`, `damaged` actors, `shielded` actors, the `enchanted` targets its enchantment was cast on, `objectsDamaged`, and `objectPlaced`; the live `debris` pieces, each with its `path`, whether it is `physics` debris, its `scale`, its `position`, and its `opacity`, which falls from 1 to 0 as it fades out; the live `hazards`, each with its `name`, `position`, `radius`, `secondsLeft` (`null` for one that stays), `hits`, and the live `particles` it shows; the placed `runes`, each with its `position`, `projectile`, and whether its blink is `lit`; `killCamPlaying`, `killCamsPlayed`, the kill cams started this session, `killCamGlides` and `killCamCuts`, how many shot changes glided or cut, and `killCamOutcome`, why the last one played or did not ([destruction](../scripting/papyrus-destruction.md), [explosions](../../skyrim/combat/explosions.md), [kill cam](../camera/kill-cam.md)) |
| `state grab` | The player's grab: `enabled` (the "Grab objects" setting), `grabsLiving` (the "Grab living actors" setting), `phase` (`idle`, `waiting` while Activate is held, `holding`), the `held` reference, the ragdoll `body` it holds by, the hold `distance`, the spring's `force` and `elasticity` scales, and `lastLetGo` (`released`, `stretched`, `heavy contact`, `stood on`, `gone`, or `no aim`) ([grab](../physics/grab.md)) |
| `state cloth` | The cape cloth: `enabled` (the "Cape cloth" setting), `stepped` (capes moved last frame), and `capes`: each cape's `actor`, `bone`, whether it `stepped` last frame, and else its `miss`: `noPlayerBody`, `noPlayerPose`, `actorNotLoaded`, `actorNotPosed`, or `boneNotPosed` |
| `state profile` | The frame profile recording: `recording`, `path` of its file, `frames` recorded, and distinct `stages` |
| `state favor` | Follower command mode: `phase` (idle, choosing, walking, waiting), `follower`, the walking `task`, `waitLeft` seconds at a spot, `lastDecision` (its `line`, and its `task`, `refusal`, or `crime`), `lastOutcome`, `pickDistance`, and `pendingWalk`: the seconds a busy follower has been asked to start its walk, or null |
| `state alarm` | The alarms a seen crime raised ([the alarm](../../skyrim/crime/reports.md#the-alarm)): `witnesses`, each actor running an Alarm package with its `ref`, `role` (`pursue`, `fight`, `done`, `flee`, or `takeBack`), the `criminal`, and how many `crimes` it holds; `fighters`, each actor that fights because of an alarm and whom it `fights`; `angry`, the witnesses a second theft made angry; `theftMarkDay`, the game day the player's recent theft mark was set, or null; `openCrimes`; `last`, the newest decision or take back; `jail`, the player's stay from arrest to release or escape, with its `sentenceDays`, the jail door `marker`, and `inCell` once the player stands in the cell, or null; `jailFollowers`, the followers waiting at the jail door ([jail](../../skyrim/crime/jail.md#followers)); and `trespass`: whether the player is `trespassing`, `warned` to leave, and whether the owner opened the cell (`cellOpened`) ([trespass](../crime/bounty.md#who-may-be-in-a-private-cell)); and `arrest`: the crime factions that count the player as an enemy (`enemies`), that seek the arrest (`seeking`), and that the player gave up to (`surrenderedTo`), and the marks `beingArrested` and `escapedJail` ([violent crimes](../../skyrim/crime/violent-crimes.md#when-guards-seek-the-arrest)) |
| `state impulses` | The knockback, explosion push, and splash settings in use, `knockdowns` (each `ref`, `phase`, and `remaining` or `elapsed` and `duration`), `splashCount`, `waterRings` (the rings on the water now), `playerWater` (the `surface`, `current`, and `push` at the player's feet, `dangerous`, and `waterType`, or null on dry land), and the newest `events`: each `knock` (`ref`, `speed`, `knockdown`, `cause`), `push` (`ref`, `impulse`, `cause`), `splash` (`ref`, `weight`, `sound`, `scale`, `model`, `position`), or `physicsDamage` (`body`, `ref`, `damage`) ([impulses](../physics/impulses.md)) |
| `state changes [--limit <n>]` | The newest world-state writes, 20 by default (`ref`, `kind`, `reset`), and whether a door transition or an interior rebuild is in flight. A cell that never settles shows the reference that keeps writing |
| `state time` | The game clock, and `sky`: the `mode` of the player's cell (`none`, `dome`, or `full`, [sky modes](../sky/modes.md)), `worldMapSky`, true while the world map forces its weather, the sun and light directions, the moons, the `moonGlare` colour, the auroras, and the drawn sky objects ([celestial sky](../sky/celestial-sky.md)). `sky.clouds`: the `drawnLayers` count and each moving cloud layer's `velocity` and `offset` ([clouds](../sky/weather.md#clouds)) |
| `state frame` | The frame counter and the timeline, the `screenFade` (the script fade's `colour`, `cover`, `running`, and `scriptOpen`, the engine fade's `engineCover` and `engineOpen`, `loadingCover` while a loading screen or its black hold covers the frame, `open` while any [fade overlay](../ui/fade-overlay.md) is open, and `holdsInput` while it drops the player's input, [fades](../../skyrim/camera/vehicle-camera.md#looking-around-while-seated)), `skippedFrames` (frames not encoded because the GPU was three frames behind), `sceneSwaps` (how often the drawn scene was replaced), `posedRagdolls` (the bodies the scene draws with their simulated pose), and `gpuMemory`: the device total, the resident render targets, textures, and buffers, the resident count, the retire list, and the streamed textures with their heap memory. `largeReferences` counts the [large references](../world/distant-lod.md#large-references) drawn with their full model past the loaded grid, and `hiddenLargeReferenceLOD` the object LOD cell segments hidden for them. `fullLODReferences` counts the Is Full LOD references drawn past the loaded grid. `coverage`: the grid `center`, the full cells `drawn`, the built cells `waiting` for their ring, the `ringCenter` of the ring on screen, `ringBuilding`, the `ringSwaps` so far, `lodVisibilityCell`, the cell whose visibility data filtered the last ring asked for (null when the ring draws every block, [visibility data](../world/distant-lod.md#visibility-data)), `distantLODBlocks`, the ring's block count, `lodVisibilityOff`, why the visibility test is off this frame (`interior`, `noCamera`, `cameraOutsideCell`, `noHeights`, or `cameraAboveCell`; null while it is on), and `nearestLODRing`, the fewest rings from the player's cell to a wanted cell that still shows LOD ([coverage](../world/cell-streaming.md#distant-lod-and-coverage)). `imageSpaceModifiers`: each running image space modifier with its `strength`, `currentStrength`, `elapsed` seconds, whether it is `held`, its `fadeIn`, and the seconds `remaining` of its fade out. `postEffects`: which [screen effects](../rendering/post-effects.md) are on, `indirectLight`, `reflections`, and `snowSubsurface` ([snow subsurface](../../skyrim/world/terrain.md#snow-subsurface)), and `snowSparkles` ([snow ground](../world/terrain.md#snow-ground)) among them, the [character light](../../skyrim/rendering/surface-shading.md#character-light) and its `strength`, `hdrDisplay` (`enabled`, `screenHeadroom`, and the `headroom` the tone map uses, [HDR display](../rendering/image-space.md#hdr-display)), `actorCameraFade` with how far each actor near the camera has [faded](../camera/actor-camera-fade.md) by its form ID, `actorRefraction` with how much each invisible actor [bends the light](../camera/actor-camera-fade.md#invisible-actors) (0 to 1, 0 past the end of its distance fade), the `depthOfField` the image space asks for (`strength`, `distance`, `range`, `blurRadius`, `skySharp`, `sides`, `usesTarget`, `focusesCentre` (code bit 7), and the view `centreWeight`), the `blur` of the running modifiers (the full-screen `radius`, `radialStrength`, the `radialCentre` on screen, and the `radialLevel` quality, [blur effects](../../skyrim/rendering/image-space.md#blur-effects)), and the weather's `volumetricLight` values. `lighting`: the `exposure` and `eyeLuminance` of [eye adaptation](../rendering/image-space.md#hdr-tone-mapping), the `imageSpace` grade (adaptation speed and strength, `white`, `saturation`, `brightness`, `contrast`, `tint`), and the `weather` colours the frame shades with, as the record's gamma values: `sunlight`, `ambient`, `directionalAmbient`, the sky colours, and the `fog`. `room`: the interior room whose lighting shows (`current`), the room it blends `from`, the `blend` share 0 to 1, and the `ambient` colour that results ([room lighting](../world/placed-references.md#room-lighting)). `regionLights`: each placed light whose `XEMI` names a region, with its `region`, `position`, and the `colour` it lights with ([window glow](../world/distant-lod.md#window-glow)). `projectileVisuals`: each `flying` projectile's `id`, `model`, whether it is `lit`, and `position`, the muzzle and blast `flashLights` with their `strength`, the shown `beams` with their `model`, `caster`, `length`, `stretch`, `alpha`, and `age` ([lightning beams](../magic/lightning-beams.md)), the live `flames` with their `model`, `position`, `direction`, `lengthShare`, whether they are `lit`, and the live `particles` of each system ([flame spells](../magic/flame-spells.md)), the `heldLights` with their `holder`, `model`, `position`, and `radius` ([carried lights](../rendering/lighting.md#carried-lights)), and the `transientLights` count ([what a projectile shows](../magic/spell-delivery.md#what-a-projectile-shows)). `soundMix`: the mix inputs, the `menuLevel`, `dialogueLevel`, `musicLevel`, and `otherVoicesLevel`, each category role's `gain` and `paused`, and the audio menu's `menuValues` by category ([sound mix](../audio/sound-mix.md)). `upscale`: the [upscaling](../rendering/upscaling.md) `method` (`off`, `temporal`, or `spatial`), the `inputSize` and `outputSize`, and the `historyResets` with their `historyResetCauses` (`settings`, `targets`, `loadingScreen`, `cameraCut`, `requested`). `complexScene`: whether the scene is complex, `treeWind`: the tree `clock` in seconds beside the `animationTime`, which runs ahead of it after long frames, the `leafDampenStart` and `leafDampenEnd` distances of the leaf motion, and the fixed `boneWind` and `bonesMove` of the bone motion ([trees](../../skyrim/world/trees.md#the-games-tree-motion)). `waterFlow`: the water `planes` in the scene, the cell `flowMaps` they use, and how many of those `loaded` with their flow noise ([flow maps](../rendering/water.md#flow-maps)), and the `cubeMaps` the water reflects with `cubeMapsLoaded` ([cube map](../rendering/water.md#cube-map-reflection)). `precipitation`: one line per `SPGD` `records` drawn, the `rainParticles` and `snowParticles` drawn over all layers, and whether a roof hides them all (`roofOccluded`) ([precipitation](../sky/precipitation.md)). `updateBands`: the `particles` systems stepped in each [update band](../core/update-bands.md), and `grassListsRebuilt`, the grass near lists built in the last frame |
| `state load` | The steps from Play to the game window that the launcher lists. Each of the `steps` has its `stage`, `title`, `mainThread` (true for a session start step, during which the launcher cannot redraw), and `ms`, or null for a step that did not run, such as the archives of a run with no launcher. `dataLoadMS` is the whole world data load, `sessionStartMS` the session start, and `sessionPhases` each session start phase with its `ms`, the first frame included |
| `state view` | What the reference game's console takes: the player's `feet`, the angles, `fovYDegrees`, the cell, `gameHour`, and `weatherFormID` ([reference game](reference-game.md)) |
| `state newgame` | The last new game started at a chosen place: `start`, `hour`, `weather`, `story`, `items`, and `raceMenu`. `start` is null before the first |
| `state music` | The music the game plays: the `musicType` editor ID and its `musicTypeFormID`, the `state` (`exploration`, `town`, `interior`, `combat`, or `special`), the `track` file with its `trackIndex` of `trackCount` and `elapsedSeconds`, `paused` while a pause holds the music, `combat`, `special` (the music type a special moment interrupted, or null), the `scripted` music types, the `ducked` types a ducking type lowered, the `layers` files that sound (one track, or a palette's layers), the `stopping` tracks still waiting for a cue point, a finale, or a palette's end, the last `refusal` ([music](../audio/music.md)), and `threat`: the battle music decision's `playerStrength`, the `enemyStrength` total of the enemies the player detects, the `threatRatio`, the `fairFights` count, whether music is `wanted`, and `musicOn` ([combat strength](../combat/strength.md)). How loud the music plays under dialogue is `soundMix` in `state frame` |
| `state sounds` | The sounds the game plays: `running` while the sound engine runs, each `playing` sound with its `id`, `file`, `category`, world `position` (null for a sound with no place, such as music), `loops`, the `rate` and `gain` its play drew, `released` once a loop was told to finish its pass, `paused` while the sound mix holds it, such as under a menu or a movie that mutes audio, and the `seconds` it has played, and the newest 32 sounds `started`, newest first, with their `file`, `category`, `position`, `loops`, `rate`, `gain`, and `secondsAgo`, so a short sound such as a landing is still seen after it ends ([audio](../audio/audio.md)) |
| `state speech` | The voice lines said now and how the last 32 ended. Each of the `lines` has its `speaker`, `file`, `state` (`loading`, `lips` while the audio waits out its delay, or `playing`), `lipSeconds` since the lip track went on the face, the `audioDelay` (the track's lead plus `fSpeechDelay`), `audioSeconds` from the audio source, `audioLength`, and `lipDrift`: how far the lips run from where the game puts them for that audio position, 0 in the game, one lip frame being 1/30 s. Each of the `ended` lines, newest first, has its `reason` (`finished`, `timer` when the speech timer ended the line and the audio plays on, `stopped`, `failed`, or `outOfRange`), `speaker`, `file`, `playedSeconds`, `audioLength`, and `time`; `lastError` is the last failure ([lip sync](../animation/lip-sync.md)) |

## Debug

Debug commands change the game state directly. `state` reads show the result
([where a debug command shows](#where-a-debug-command-shows)).

### World and time

Every teleport ends with the player standing on the ground below the placed spot. A spot under
the world stands on the surface above it, and a spot in deep water floats at the surface
([placement](../camera/player-camera.md)).

| Command | Does |
| --- | --- |
| `debug teleport --cell <editorID>` | Goes to any cell in the load order, such as `--cell WhiterunBanneredMare` |
| `debug teleport --x <n> --y <n> [--worldspace <editorID>]` | Goes to an exterior cell grid. `--worldspace DLC2SolstheimWorld` goes to another worldspace first |
| `debug teleport --pos x,y,z` | Moves to a position in the current cell or worldspace. Interior positions are local |
| `debug teleport --ref <ref>` | Moves next to a placed object or actor. One outside the loaded cells is found by FormID in any exterior or interior cell |
| `debug view --pos x,y,z --yaw <deg> [--pitch <deg>] [--worldspace <editorID> \| --interior <formID>] [--hour <h>] [--weather <formID>]` | Sets a whole view at once, as `reference follow` sends it. `--pos` is the feet. A `--yaw` of 0 looks east (+X) and turns towards north. A positive `--pitch` looks up. `--hour` is 0 to 24 |
| `debug time <hour>` | Sets the hour, 0 to 24, such as `debug time 13.5` |
| `debug weather [<editorID or FormID>]` | Forces a weather at once, named by its editor ID or its hex FormID, without a fade, because a paused game never finishes one. No ID clears the forced weather |
| `debug newgame --at <start> [--hour <h>] [--weather <editorID>] [--story <state>] [--items <preset>] [--no-racemenu]` | Starts a new game at a place, as the launcher's Play does ([new game at a chosen place](../ui/main-menu.md#new-game-at-a-chosen-place)). `<start>` is `cell:EditorID`, `exterior:Worldspace:X:Y`, or `marker:Worldspace:Plugin:ObjectID`; `openskycli places --all` prints the start of each named interior and map marker. `--story` is `not-started`, `helgen-hadvar`, or `helgen-ralof`. `--items` is `none`, `warrior`, `archer`, `mage`, or `thief`. The race menu opens on arrival unless `--no-racemenu` is given. A refused weather or item shows as a notification |
| `debug rest <hours> [--sleep]` | Passes 1 to 24 hours as the wait menu does, or as the rest menu with `--sleep` |
| `debug fasttravel <marker>` | Fast travels to the map marker with this name, such as `Riverwood`, as the map does, without its refusals. The loading screen covers the trip |

### Actors and the player

| Command | Does |
| --- | --- |
| `debug av <name> --value <v>` or `--mod <d>` `[--ref <ref>]` | Sets the base value, as `SetActorValue` does, or adds to the current value, of an actor (default `player`), such as `debug av Health --value 50`. A primary's current value moves with its maximum. Replies `before`, `value`, and `base` |
| `debug item <editorID> [--count <n>] [--ref <ref>] [--equip] [--left]` | Adds an item to a container (default `player`), 1 by default. A negative count removes it. `--equip` then equips it on the player; `--left` equips a one-handed weapon in the left hand |
| `debug perk <editorID> [on\|off]` | Gives the player the perk, or takes it with `off`, as `Actor.AddPerk` does, abilities included. Answers `changed` and `owned` |
| `debug form werewolf\|vampirelord\|none` | Puts the player in a beast form: takes off all worn items, then sets its race and `SetBeastForm`, without the rest of the change scripts. `none` ends it. Answers `form` |
| `debug kill <ref>`, `debug resurrect <ref>` | Kills or brings back an actor, not the player |
| `debug decapitate <ref>` | Cuts a dead actor's head off, as a severing killing blow does: the body rebuilds with the neck stump and the head falls. Answers `severed` |
| `debug subgraph <ref> --event <name>` or `--var <name> --value <v>` | Sends an event or sets a variable, as `PlaySubGraphAnimation` or `SetSubGraphFloatVariable` does. Answers `taken` and the actor's sub-graphs |
| `debug sound on\|off` | Mutes or unmutes the game's whole sound output. Answers `muted` |
| `debug profile on\|off [--out <file>]` | Starts or stops a frame profile recording. `--out` is a new `.sqlite` file; the CLI's default is `.logs/frame-profile/<UTC time>/profile.sqlite`. Answers `recording`, `path`, and `frames` ([frame profiler](frame-profiler.md)) |
| `debug paired <ref> <target> <idle>` | Plays the `IDLE` with this editor ID on the actor with the target, ignoring its conditions, as `PlayIdleWithTarget` does. A paired idle plays on both ([paired animations](../animation/paired-animations.md)). Answers `chosen`, `failure`, and `pairs` as `state paired` gives them |
| `debug translate <ref> <to> [speed]` | Moves a reference to the `x,y,z` position at `speed` units a second (100 by default), keeping its rotation, as `TranslateTo` does ([translation](../scripting/papyrus-translation.md)). Answers `started` and `translations` as `state scripts` gives them |
| `debug angle <ref> <degrees>` | Sets a reference's X, Y, and Z angles to the `x,y,z` degrees, as `SetAngle` does. An actor other than the player keeps only the heading, because a script turn clears its ground tilt ([actor tilt](../actors/actor-tilt.md)). Answers `rotationDegrees`, the angles written |
| `debug drunk <ref> on\|off` | Raises `DrunkStart` or `DrunkStop` on the actor's graph, as the idles `IdleDrunkStart` and `IdleDrunkStop` do. Answers `taken` |
| `debug camera <fly\|first\|third>` | Switches the camera to the developer fly view, first person, or third person. Toggle POV never reaches the fly view |
| `debug avoidance <on\|off>` | Sets the game's `bUseVelocityObstacles` switch for every walker. `on` is the game's default. The `moverSteering` value of `state packages <ref>` shows how a walker steered ([blocked walks](../ai/velocity-obstacles.md)) |
| `debug seatlook <yaw> [on\|off]` | Turns a seated player's view `yaw` degrees from the seat's facing, positive to the right, and sets the cart view flag with `on` or `off`. The next frame clamps the turn to the seat's limit. Answers the `seatedLook` values of `state player`. Fails when the player is not seated ([camera on a vehicle](../../skyrim/camera/vehicle-camera.md#looking-around-while-seated)) |
| `debug knock <ref> <damage>` | Knocks an actor back as a melee hit of `damage` from the player would, without the damage. Answers `knocked`, `speed`, and `knockdown`; a killing hit does not knock |
| `debug knockdown <ref> [magnitude]` | Knocks an actor down as a ragdoll, away from the player, at `magnitude` Havok metres a second (10 by default; negative pulls), as `PushActorAway` does. Answers `knocked` and `ragdoll` ([knockdown](../../skyrim/physics/ragdoll.md#knockdown)) |
| `debug eyes <ref> <txst>` | Draws an NPC's eyes with a texture set, as `Actor.SetEyeTexture` does, until its cell unloads |
| `debug link <ref> <node> <other> <othernode> [on\|off]` | Adds or removes the constraint `Game.AddHavokBallAndSocketConstraint` makes, through its script hook. Answers `changed` and `constraints` |
| `debug sit [<ref>] [--furniture <ref>]` | Seats the actor (default `player`) in that furniture, or in the nearest loaded one with a free seat |
| `debug stand [<ref>]` | Gets the actor up from its seat |
| `debug teammate <ref> [--off]` | Sets the player-teammate flag, as `SetPlayerTeammate` does, so a hold of `activate` on the actor opens command mode |
| `debug relationship <ref> <rank>` | Sets the actor's relationship rank toward the player, -4 to 4, as `SetRelationshipRank` does. The reply gives `rank` and `firstFriendRank`, the rank the pair first reached as friends. The rank now decides how much the player may take from the actor's faction ([crime](../crime/bounty.md)) |
| `debug favor <ref> [--target <ref>] [--exit]` | Puts a follower in command mode. `--target` commands it to use that reference, or to go to an `x,y,z` spot. `--exit` leaves command mode |
| `debug flight <ref> takeoff\|land\|perch\|hasty\|crash\|grab [<target>]` | Makes an actor whose race flies take off, land, land on the nearest perch, make a hasty or crash landing, or catch the target in flight. On the ridden dragon it gives the rider's land order or calls it off |
| `debug quest <editorID> <stage>` | Sets a quest stage |

### Scripted changes

These do what a script or a console line does, through the same rules the Papyrus natives use.
A form is the load-order hex FormID the reference game's console takes, so one line works in
both games. A reference may also be one outside the loaded cells.

| Command | Does |
| --- | --- |
| `debug imod <modifier> [--strength <x>] [--fade <s>] [--crossfade] [--off]` | Applies an image space modifier, as `ImageSpaceModifier.Apply` does, at a strength (1 by default) after a fade in. `--crossfade` holds it at full strength until removed, as `ApplyCrossFade` does. `--off` removes it over the fade. Answers `modifiers`, as `state frame` gives them |
| `debug cast <spell> [--ref <ref>] [--target <ref>]` | Casts a spell from a caster (default `player`) at a target, as `Spell.Cast` does |
| `debug spell <spell> [on\|off] [--ref <ref>]` | Gives an actor (default `player`) a spell, as `Actor.AddSpell` does, or takes it with `off`. |
| `debug equipspell <spell> [--hand left\|right\|both] [--ref <ref>] [--off]` | Readies a spell in an actor's hand (default: the right hand of `player`), as `Actor.EquipSpell` does; the actor learns the spell first. `--off` clears the hand when it holds the spell, as `UnequipSpell` does. Answers `changed` per hand. The hand art shows once the hands are drawn |
| `debug shout <shout> [--words <n>]` | Gives the player a shout and readies it, as `Actor.AddShout` and `EquipShout` do, and teaches and unlocks its first `--words` words (1 to 3, default 3), as `Game.UnlockWord` does. The word notices and the misc stats are left out. Answers the `shout` and the `words` taught. The `shout` action also needs `AllowShoutingPerk`, which the main quest gives: add it with `debug perk AllowShoutingPerk` in a new game |
| `debug enable <ref>`, `debug disable <ref>` | Enables or disables a reference, as `ObjectReference.Enable` and `Disable` do. Answers `enabled` |
| `debug activate <ref> [--by <ref>]` | Activates a reference, as `ObjectReference.Activate` does, with the player or `--by` as the activator. No aim is needed. Answers `used`, what the function returns: false when the use is refused or blocked |
| `debug grab [<ref>]` | Turns the view to a loose object or a body and holds it as holding Activate does, until `debug grab` with no reference or an Activate press. Fails when the "Grab objects" setting is off or the reference cannot be held |
| `debug release <id>` | Lets a looping sound, by its `id` from `state sounds`, finish its pass and end, as a `SoundRelease` animation event does. Vanilla animations release no looping sound, so this is the way to see it |
| `debug delete <ref>` | Deletes a reference, as `ObjectReference.Delete` does. Answers `deleted` |
| `debug lock <ref> [on\|off]` | Locks or unlocks a reference, as `ObjectReference.Lock` does. A reference with no lock gets level 1. Answers `locked` and `level` |
| `debug decal <ref> [--height <units>]` | Strikes a loaded actor as a one-handed blade does: the blade's impact for the actor's race material plays on its side facing the player, 100 units above the feet by default, and leaves its decal on the body. Answers `placed` and `skinDecals`, the bone each decal rides |
| `debug combatstyle <ref> [<style>]` | Sets the combat style (`CSTY`) of one placed actor, as the `SetCombatStyle` console command does. Without a style, the actor's own style is removed. Answers `style` |
| `debug detectionevent <level>` | Makes a sound event of the player at the player's feet, as `CreateDetectionEvent` does ([detection events](../ai/detection-events.md)). `level` is 10 for a silent sound, 50 for a normal one, and 200 for a very loud one. Answers the `level` and the `position` |
| `debug complexscene <value>` | Changes the complex scene count of the next frame: 0 takes 1 away, and any other number adds 1. Answers the `change` ([blood around a hit](../combat/body-parts.md#blood-around-a-hit)) |
| `debug damage <ref> <amount>` | Damages a destructible object through its `DEST` stages, as `ObjectReference.DamageObject` does, so a stage swaps its model and throws its debris. Answers the object's `healthLeft`. An object with no destruction data is `notFound`. `state destruction` shows the stages and the debris ([destruction](../scripting/papyrus-destruction.md)) |
| `debug impact <ref> <impacts> [--node <name>] [--dx <x>] [--dy <y>] [--dz <z>] [--length <units>]` | Plays an impact data set (`IPDS`) where a pick from a reference meets a surface, as `ObjectReference.PlayImpactEffect` does: the pick runs from the reference, or from its named node, along the world direction, straight down by default, for 512 units by default. The surface's material picks the impact, which plays its effect and sound and leaves its decal along the surface ([decals](../rendering/decals.md)). Answers `played` |
| `debug spawn <base> [--at <ref>]` | Places a new reference of a base object at a reference (default `player`), as `PlaceAtMe` does. At the player it stands 128 units ahead, facing the player. Answers the new `ref`, which `state actors` and `--ref` use |

### Menus and screens

| Command | Does |
| --- | --- |
| `debug book <id>` | Opens the book menu on the book or note with this editor ID, as reading it from the inventory does. `state menu` `bookModel` shows the 3D book |
| `debug racemenu [--limited]` | Opens the race menu, as the console's `ShowRaceMenu` does. `--limited` is `Game.ShowLimitedRaceMenu` |
| `debug skillsmenu [--sky\|--no-sky] [--levelup <n>]` | Opens the skills menu as the Quick Stats key does. The reply comes before the menu: it opens after the fade to black, up to 1 second later. `--sky` or `--no-sky` turns the perk sky on or off. `--levelup` first earns 1 to 10 character levels. The menu gives one level per attribute pick |
| `debug fade <out\|in> [--white] [--delay <s>] [--duration <s>]` | Fades the screen to black, or to white with `--white`, as `Game.FadeOutGame` does |
| `debug cartmode on\|off` | Puts the HUD into or out of cart mode, as `Game.SetHudCartMode` does |
| `debug loadscreen [<id>]` | Holds the `LSCR` screen with this editor ID on screen. No ID releases it and starts its fade |
| `debug playbink <file> [--interruptible]` | Plays a Bink movie from `Data\Video`, such as `BGS_Logo.bik`, as `Game.PlayBink` does. `--interruptible` lets a key skip it |
| `debug skipbink` | Ends the playing movie, even one a key cannot skip |
| `debug titles <step>` | `show` or `hide` the opening titles of `interface\titles.swf`, or plays one clip such as `Sequence1`, through the `MQ101` script hooks |
| `debug gamepad [--count n] [--press down,a]` | Reports `n` gamepads (0 to 3) to the menu movies when fewer are connected, and presses gamepad buttons (`a`, `b`, `x`, `y`, `up`, `down`, `left`, `right`, `lb`, `rb`, `lt`, `rt`, `l3`, `r3`, `start`, `back`) on the next frame. Outside a menu the press plays the game, as the control map's gamepad column says |

### Rendering

| Command | Does |
| --- | --- |
| `debug overlay <layer> on\|off` | Turns a debug overlay (`navmesh`, `path`, `detection`, `hud`, `ui`, `particlesystems`) or a render layer (`statics`, `actors`, `distantlod`, `terrain`, `grass`, `water`, `sky`, `particles`) on or off |
| `debug channel <mode>` | Shows one debug channel of the scene pass: `off`, `wireframe`, `worldnormals`, `texturecoordinates`, `miplevel`, `shadowcascade`, `layercategory` |
| `debug setting [<id=value,...>]` | Applies player settings, such as `rendering.indirectLight=on`, over the saved ones without saving them, so a capture can show a feature on and off at one view. Each call replaces the last list; no list, or an empty one such as `""`, restores the saved settings. Answers `settings`, the applied values |
| `debug shadows <off\|low\|high>` | Sets the sun shadow tier until the renderer is rebuilt; `shadowLights` reads how many point lights drew a cube shadow last frame |

### Where a debug command shows

| Command | Read it back with |
| --- | --- |
| `debug skillsmenu --levelup`, then the attribute picks | `state player` `level`. A frozen leveled roll keeps its level until its cell resets (`debug rest 240` away from it) |
| `debug link` | `state actors` `constraints` |
| `debug relationship` | `state target` `theft` on an item of the actor's faction |
| `debug eyes` | `state actors` `eyeTexture` |
| `debug decapitate` | `state actors` `severed` |
| `debug fade` | `state frame` `screenFade` |
| `debug cartmode` | `state menu` `hud.cartMode` and `hud.modes` |
| `debug combatstyle` | `state actors` `combatStyle` |
| `debug detectionevent` | `state actors` `detection.soundEvent` |
| `debug complexscene` | `state frame` `complexScene` after one step |
| `debug loadscreen` | `state menu` `loading` |
| `debug playbink` | `state menu` `bink.frame` and `bink.lastOutcome` |
| `debug titles` | `state menu` `titles` |
| `debug imod` | `state frame` `imageSpaceModifiers` and `lighting.imageSpace` |
| `debug spell` | `state player` `spells`, and the HUD line in `state menu` `hud.notifications` |
| `debug equipspell` | `state player` `casting.hands.<hand>.readied`, and `state effects` for the hand art graphs |
| `debug shout` | `state player` `voice` after a `shout` press |
| `debug enable`, `debug disable` | `state frame` `largeReferences` for a large reference's enable parent |
| `debug decal` | `state actors` `skinDecals` |
| `debug impact` | `state effects` `worldDecals` |
| `debug gamepad` | `state menu` `movie.focus`, `movie.focusLabel`, `movie.pointerTarget` (the clip a click reaches), `movie.pointerTop` (the topmost clip under the cursor), `movie.controllers`, and `movie.platform`; `gamepad.count` and `gamepad.lastUserEvent`, the last gameplay event a gamepad pressed, such as `Jump` |

## Console

The [developer console](game-console.md) runs one line at a time, from its window or from these
commands. They work with no game running, except a line that needs the game.

| Command | Does |
| --- | --- |
| `console run <line>` | Runs `line` as if typed in the console, and replies with `ok` and the printed `lines`. Quote the line: `console run "coc Riverwood"`. The line shows in the window's output and history |
| `console open` | Shows the console window, also with the "Developer console" setting off |
| `console close` | Hides the console window |
| `state console [--limit <n>]` | Whether the window is shown, whether a line runs, the last 20 history lines, and the last `n` output lines (50 by default) with their kind: `input`, `output`, `error`, or `info` |

## Benchmark

| Command | Does |
| --- | --- |
| `benchmark [quick\|standard\|full] [--scenes a,b] [--set id=v,id=v] [--no-overlay] [--no-load-passes] [--screenshots] [--windowed\|--full-screen] [--size WxH] [--sound] [--capture <id>] [--out <absolute dir>]` | Flies the benchmark tour, hidden and muted by default, and replies when it ends, with the result folder, `comparable`, `stopped`, the failed scenes, and the summary |
| `benchmark --stop` | Stops a running tour. The scenes measured so far are kept |

The tour takes over the camera, the clock, and the HUD until it ends
([benchmark](benchmark.md)).

## Events

| Command | Does |
| --- | --- |
| `events [--filter a,b] [--since <seq>]` | Lists the ring buffer of recent events |
| `events --follow [--filter a,b] [--since <seq>] [--timeout <s>]` | Streams events as they happen. `--filter` keeps only those kinds, and `--since` only events after that sequence number |
| `events --until <kind> --timeout <s>` | Waits for the first event of that kind after the call |

| Event kind | Fires when |
| --- | --- |
| `cell.loaded`, `cell.unloaded` | A cell finishes loading or unloads |
| `activation`, `activation.refused` | The player uses a reference, or the game refuses it |
| `menu.opened`, `menu.closed` | A menu opens or closes |
| `combat.hit` | A hit lands |
| `actor.death` | An actor dies |
| `quest.stage` | A quest stage is set |
| `script.error` | A Papyrus script faults |
| `log` | The engine writes a log line; the event carries its `category` and `message` |
| `time.paused`, `time.resumed` | The clock stops or starts |

## Scripts

A script is a JSONL file: one JSON object per line. A line that starts with `#` is a comment.

```text
{"command": "time.pause"}
{"command": "debug.av", "args": {"name": "Health", "value": 50}}
{"command": "state.av", "args": {"ref": "player", "name": "Health"}, "expect": {"value": 50}}
```

| Key | Means |
| --- | --- |
| `command` | The command, with a dot between its words |
| `args` | The arguments. `--record <file>` on any call writes the exact keys |
| `expect` | Dotted paths into `result` and the value each must have. Numbers match within 0.0001 |
| `until` | A read sent after each run of the line: `command`, `args`, `expect`, and `times`. The line runs again until the read meets `expect`, at most `times` times, 1 to 10000 |

In `expect`, a value may be an object of tests instead: `{">=": 160}`, `{"<=": 2}`,
`{"!=": null}`, or `{"contains": 40}`, which searches an array or a string. This line plays
the cart ride in no-draw steps until `MQ101` reaches stage 75, and fails after 20 runs:

```text
{"command": "time.step", "args": {"n": 1800, "draw": false}, "until": {"command": "state.quest", "args": {"id": "MQ101"}, "expect": {"stage": {">=": 75}}, "times": 20}}
```

The scripts in `tools/scenarios/` play a quest from a new game. `tools/scenarios/run.sh <name>`
starts a hidden, muted game on the title menu, plays `<name>.jsonl`, and quits. The replies go
to `.logs/scenarios/<UTC timestamp>/`. A scenario needs the user's install, so CI does not run it.
`--keep` leaves the game running after the script, also when a line fails, so you can look at
the state or go on by hand; `--visible` shows the window.
