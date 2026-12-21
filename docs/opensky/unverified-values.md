---
type: Reference
title: Unverified values
description: Every value and rule OpenSky chose without a source, with the page that explains it,
  so each one can be checked against the game later.
tags: [engine, verification]
---

# Unverified values

Some numbers and rules have no open source: no record, setting, or wiki page gives them, so
OpenSky picks a value. Each row names the value, OpenSky's choice, and the page with the detail
and its sources, so it can be checked later against the [reference game](tools/reference-game.md).

## How to use this page

- A change that adds a value without a source adds a row here, and marks the value on its own
  page as OpenSky's choice.
- A row whose value is then confirmed is removed. The source goes on the subsystem page.
- A value that differs from the game, once measured, becomes a `gap` issue (`AGENTS.md`), and
  its row is removed. The page then gives the game's value.

## Combat

The combat values are on their own page: [unverified combat values](combat/unverified-values.md).

## Magic

| Value or rule | OpenSky's choice | Page |
| --- | --- | --- |
| Actor splash size | The capsule's centre height × the actor's scale stands in for the radius of the actor's 3D world bound; the player uses the standard capsule in both views | [walk mode](../skyrim/world/walk-mode.md#other-water-reactions) |
| Alpha-0 hit areas | An alpha-0 clip with its own mouse handler catches the pointer; nothing inside an alpha-0 subtree does | [AS2 input](ui/as2-input.md) |
| Decal parallax | Plain parallax moves the decal texture by (height × 0.08 − 0.04) along the view; parallax occlusion reaches 0.04 × the `DODT` parallax scale deep | [decals](rendering/decals.md) |
| Light shadow LOD factor | The factor in the shadow distance cut is 1 | [shadows](rendering/shadows.md#what-opensky-draws) |
| Menus that blur the world | The Tween, inventory, and magic menus hold the `IMID` modifier; other menus do not | [Tween menu](ui/tween-menu.md#blur) |
| Shout card recharge | The recovery time of the last unlocked word, or the first word with none unlocked, times Shout Recovery Mult | [magic](ui/magic-menu.md#magic-menu) |
| Magic menu tab order | Schools as Alteration, Illusion, Destruction, Conjuration, Restoration, then shouts, powers, active effects | [magic](ui/magic-menu.md#magic-menu) |
| Power in the voice slot | It casts at the press with no charge time, also while a hand casts | [spellcasting](magic/spellcasting.md#abilities-and-powers) |
| Subtitle of a far speaker | A line a script plays in the player's head for an actor that is not loaded shows no subtitle | [Papyrus world reads](scripting/papyrus-world-reads.md#say) |
| Ward power cap | `strongest ward x (base + mult x Restoration)`, so 1.3 x the stronger ward | [magic archetypes](magic/archetypes.md) |
| Ward charge-up | A straight line over one second | [magic archetypes](magic/archetypes.md) |
| Ward order | A ward applies before absorption | [spell delivery](magic/spell-delivery.md) |
| Ward charge rate and break stagger | OpenSky's numbers | [spell delivery](magic/spell-delivery.md) |
| Area and range cost terms | Area: `1 + mult x area`; range: a multiplier on aimed and target spells | [spellcasting](magic/spellcasting.md) |
| Staffs | Right hand only; whether the staff graph raises the cast event is not confirmed | [spellcasting](magic/spellcasting.md) |
| Light and other spell radii | OpenSky's radius | [magic archetypes](magic/archetypes.md) |
| Telekinesis hold distance and throw speed | OpenSky's numbers | [magic archetypes](magic/archetypes.md) |
| Paralysis ragdoll speed scale | OpenSky's scale | [magic archetypes](magic/archetypes.md) |
| Shout times | How `fShoutTime1` and `fShoutTime2` are used | [shouts](magic/shouts.md) |
| Favour test crime value | The bounty the crime would cost, for every kind but theft and a werewolf transformation | [Crime](crime/bounty.md) |

## Actors, AI, and detection

| Value or rule | OpenSky's choice | Page |
| --- | --- | --- |
| Update bands | Every frame to 1,024 units, 30 a second to 2,048, 15 a second to 6,144, 5 a second further | [update bands](core/update-bands.md#the-bands) |
| Far NPC movement | Waits at most 1/15 s; walk steps of 1/60 s in the `near` band and 1/30 s further out | [update bands](core/update-bands.md#systems-that-use-the-bands) |
| Far perception observers | Built again in the update bands, measured from the player | [update bands](core/update-bands.md#systems-that-use-the-bands) |
| Encumbrance slowdown | Worn armour weight after perks, `fMoveWeightMin` 0, `SpeedMult` / 100 after it | [walk mode](world/walk-mode.md#speed) |
| Fast walk and jog speed | The two interpolation settings, not a fixed 0.25 and 0.5 | [walk mode](world/walk-mode.md#speed) |
| Detection constants | Twelve values, such as a 90-degree half view cone | [detection constants](ai/detection-constants.md#openskys-own-constants) |
| Crouch visual factor and light level scale | 0.5; one luminance unit is level 100 | [detection](ai/detection.md) |
| `GetLightLevel` scale | Light level times 100 | [actor natives](scripting/papyrus-actor-natives.md) |
| Horse sprint drain and HUD | The player's sprint drain at no worn weight; the stamina meter shows the horse's stamina | [riding](../skyrim/world/riding.md#sprint-and-stamina) |
| Head tracking | Angles in degrees; behind angle and neck share | [head tracking](animation/head-tracking.md) |
| Face morph settings | Units read as seconds; eye offsets as radians | [face morphs](actors/face-morphs.md) |
| Navigation | 512-unit gait rule | [navigation](ai/navigation.md) |
| Static-pathing patrol | Points every 128 units along the curve; the closest-point distance on the ground plane; a long body steers with its end radius; a walk that cannot start is sent again | [static-pathing patrols](ai/static-pathing-patrols.md) |
| Package departure grace | An actor missing from the resident cells keeps its package for 1 s and 120 frames | [package schedules](ai/package-schedules.md#walking-into-another-cell) |
| Long body pivot | A capsule of radius 18 under the centre, up to the body capsule, with the probe height as its step height | [character shapes](physics/character-shapes.md#long-bodies) |
| `GetCurrentAIProcedure` of procedures not measured | -1 | [world condition functions](scripting/condition-functions-world.md#packages) |
| Package fallback on a blocked path | A guess at the game's rule | [package schedules](ai/package-schedules.md) |
| Package steps in one call | 16 deep per actor; a deeper result waits for the next tick | [package schedules](ai/package-schedules.md#procedure-tree) |
| Scene package wait | A scene does not wait forever on its package | [scenes](dialogue/scenes.md) |
| Random conversation answer wait | 2 s for the scene of a started quest to take the speaker | [random conversations](dialogue/random-conversations.md) |
| Social look and reaction timing | A look lasts 10 s; a walker moves 5 units a second; watchers and finders are searched once a second | [random conversations](dialogue/random-conversations.md) |
| Body finder walk limit | A finder gives up its walk after 30 s | [random conversations](dialogue/random-conversations.md) |
| Sandbox Allow Conversation default | On when the package sets no value | [sandbox](ai/sandbox.md) |
| Idle line search miss | The NPC waits the idle-line window before it searches again | [dialogue](dialogue/runtime.md) |
| Follower commands | 0.5 s wait; acts at 128 units | [follower commands](ai/follower-commands.md) |
| Assault alarm member | The resident member nearest the player | [guard response](crime/guard-response.md) |
| Default `NAM7` weight | 50 | [actor resolution](actors/actor-resolution.md) |
| Combat weapon choice | Picked once, not scored again in a fight | [actor resolution](actors/actor-resolution.md) |
| Idle naming and entry side rules | Read from names seen on the install | [idle runtime](animation/idle-runtime.md) |
| Hearing range of a combat detection line | 4096 units from the player | [combat detection dialogue](combat/detection-dialogue.md#in-opensky) |
| Furniture rotation | Reset on standing up | [furniture](world/furniture.md) |
| Height limit for arriving at furniture | 128 units | [furniture](world/furniture.md#arriving-at-the-seat) |
| Longest wait for the turn to a seat's heading | 3 s, then the actor sits | [furniture](world/furniture.md#arriving-at-the-seat) |
| A kept seat with no next package | The actor gets up on the next package pass | [furniture](world/furniture.md#sitting-down-and-standing-up) |
| Weapon change while drawn | Sheathe the old hand, then draw the new one | [combat graph names](combat/graph-names.md) |
| Vehicle trailer and gait clips | An approximation of the game | [vehicles](world/vehicles.md) |
| Cart tow line | Wheel friction of half of gravity on a free cart; front axle swing 7 rad/s at damping 0.5. The play of 8 units is the lag seen in the game | [vehicles](world/vehicles.md#towing) |
| When a towed cart counts as standing | Speed under 1 unit/s and front axle swing under 0.01 rad/s for 0.5 s, behind a hitch that has not moved | [vehicles](world/vehicles.md) |
| Dragon landing path heights | The curve's point heights run evenly from the dragon's height to the approach point's, before the stored-height raise | [dragon flight](world/dragon-flight.md) |
| Graphless dragon turn share | A dragon without the graph's synced speed turns at its cruise speed's share of the turn gain, not the run speed's | [dragon flight](world/dragon-flight.md) |
| Dragon orbit curve length | An orbit curve is cut into pieces of 6 points, the most one curve holds less its two ends | [dragon flight](world/dragon-flight.md) |
| Dragon package arrival | A package point counts as reached within the circle radius + 512 units, flat; the radius draw uses OpenSky's seed | [dragon flight](world/dragon-flight.md) |
| Dragon landing markers | The land and crash zone markers are the bases `DragonMarker` and `DragonMarkerCrashStrip`, matched by their editor IDs; only an injured dragon takes the combat land step | [dragon flight](world/dragon-flight.md) |
| Ridden dragon recovery step | The point snaps to the player at once, because a trip is under way | [dragon riding](world/dragon-riding.md) |
| Far tilt view cone | A far walker counts as seen within 55 degrees either side of the camera's forward axis | [actor tilt](actors/actor-tilt.md) |
| Dragon rider target lock | The candidates are taken nearest first; a lock that moves ends the attack order; the notification text is "No target in range."; Switch Target looks 60 degrees | [combat assist](combat/assist.md#in-opensky) |
| Dismount without race data | 50 units left of the saddle, 65 up | [riding](../skyrim/world/riding.md#mounting-and-dismounting) |
| Mount or dismount without its end event | Ends after 8 s, or 45 s for an NPC mounting a flying mount; the game has no limit | [riding](../skyrim/world/riding.md#mounting-and-dismounting) |
| Driven actor stands still | Below 0.5 units per second | [riding](world/riding.md) |
| Follower without a Morality value | Morality 3: commits no crime | [package schedules](ai/package-schedules.md) |
| Package line time | 3 s for a line with no voice length | [package schedules](ai/package-schedules.md) |
| Aim and light points on a body | A spell aims at the capsule's middle; detection reads light at half the eye height | [detection](ai/detection.md) |
| Starting third-person zoom | A new game starts the zoom where the camera sits at the old fixed framing distance, about 167 units | [player camera](camera/player-camera.md#camera-modes) |
| First-person spring fade speed | The 500 units a second is measured across the ground, so the vertical snap of a step up keeps its trail | [player camera](camera/player-camera.md) |
| Cart tilt lag | The towed cart's up axis trails the ground plane under its wheels with a 0.2 s time constant, the middle of the docs' 0.1 to 0.3 s estimate | [camera on a vehicle](camera/vehicle-camera.md) |
| Trigger event order across volumes | On one frame, enters from all volumes go before leaves | [trigger volumes](physics/trigger-volumes.md#enter-and-leave) |
| Wheel climb limit | A towed cart's wheel probe starts at most 64 units above last frame's wheel plane | [cart tow rig](world/cart-tow-rig.md#what-opensky-follows) |
| Wheel hull corners | Each wheel hull has 36 corners, with a corner under the hinge when the cart is linked | [camera on a vehicle](camera/vehicle-camera.md) |
| Seated look rate | A seated player's yaw offset turns at the free look's rate | [camera on a vehicle](camera/vehicle-camera.md) |

## Animation graphs

| Value or rule | OpenSky's choice | Page |
| --- | --- | --- |
| Spine `Pitch` sign and `TargetLocation` distance | Not checked against the game | [actor state graph](animation/actor-state-graph.md) |
| Actor graph update order | OpenSky's order | [actor state graph](animation/actor-state-graph.md) |
| Damped graph variables | OpenSky's blend and damping rates | [actor state graph](animation/actor-state-graph.md) |
| Drunk state in a save | Not confirmed | [actor state graph](animation/actor-state-graph.md) |
| Player attack timing during an attack | The values read at rest, every step | [actor state graph](animation/actor-state-graph.md#attack-timing) |
| `IsInCastState` on the player | 1 while either hand casts | [actor state graph](animation/actor-state-graph.md#variables-left-unwritten) |
| Additive clip order | OpenSky's order | [behaviour runtime](animation/behavior-runtime.md) |
| Two clip rules | Not confirmed | [behaviour clips](animation/behavior-clips.md) |
| Animation and skeleton split | A guess from the objects | [HKX behaviour](animation/hkx-behavior.md) |
| Paired idle and kill-move test | An `IDLE` event starting `pa_`, `pa_KillMove` | [paired animations](animation/paired-animations.md) |
| Fall at an idle start | The player's graph hears no fall or landing on the step that raises an idle, because the idle may move the player | [paired animations](animation/paired-animations.md#where-opensky-differs) |
| A graph that takes `PairEnd` | One that declares the event | [paired animations](animation/paired-animations.md#ending-a-pair) |
| Paired animation time limit | 30 s while no synchronized clip stops; the game has no limit | [paired animations](animation/paired-animations.md#ending-a-pair) |
| NaN in a clip track | Read as the part's identity | [animation](animation/hka-animation.md) |
| State machine random seed | Seed `0x5EED` for every instance | [state machines](animation/behavior-state-machines.md#transitions) |
| Pose matching frame heading | Removed about up before matching | [behaviour runtime](animation/behavior-runtime.md#pose-matching) |
| Pose matching pelvis speed | Live pelvis travel per second, in model space | [behaviour runtime](animation/behavior-runtime.md#pose-matching) |

## Items, crime, and progression

| Value or rule | OpenSky's choice | Page |
| --- | --- | --- |
| 3D book lights | Falloff exponent 1, and no ambient or sun light in the book scene beside the two book lights | [books](../skyrim/ui/books.md#placement-and-lights) |
| Equip icon of a two-handed weapon | `ES_RIGHT_EQUIPPED`, the right-hand icon | [inventory menu](ui/inventory-menu.md#list-data) |
| Quest items in jail | They stay on the player in every stay; a real jail hides them from the inventory menu | [jail](../skyrim/crime/jail.md#the-two-parameters-in-the-game) |
| Other drop directions | The first is 36 degrees to the right of the look, the last is the look's own heading, level | [dropped items](items/dropped-items.md#the-player) |
| Free place for a drop | The sphere test uses the item's radius less 0.1 units | [dropped items](items/dropped-items.md#the-player) |
| Lockpick widening per broken pick | Counts the picks broken on the open lock only | [locks](world/locks.md) |
| Ingredient use settings | Not read: the install adds 0 uses, so no effect is ever taught | [alchemy](items/alchemy.md) |
| Made enchantment default name | The base names joined by ` + ` when the player gives none | [enchanting](items/enchanting.md#enchanting-menu) |
| Forge tab of each material keyword | Iron banded, steel plate, scaled, Stormcloak, dragonplate, dragonscale, and dragonbone as listed; other materials, such as silver and the Dawnguard sets, go under Misc | [crafting](ui/crafting-menu.md#crafting-menu) |
| Lock with no `XLOC` | Level 1 when Papyrus locks it | [locks](world/locks.md) |
| Lockpick turn and return speed | 1.5 turns a second, return speed 3 | [locks](world/locks.md) |
| Quest items | Marked per base form, not per reference | [inventory menu](ui/inventory-menu.md) |
| Sell price cap | `fBarterSellMax` 0.95 from the CK settings list; no plugin sets it | [barter](items/barter.md) |
| Barter shown price | The movie's use of the multipliers is a guess | [barter](items/barter.md) |
| Alchemy value | Before or after perks is not confirmed | [alchemy](items/alchemy.md) |
| Werewolf first change | The bounty is counted per faction | [crime](crime/bounty.md) |
| Time a warned stranger gets | 30 s before the owner tries to lock its doors again | [crime](crime/bounty.md#owners-that-lock-their-doors) |
| Crime warning timer | OpenSky's reading of `fWarningTimer` | [crime](crime/bounty.md) |
| Jail skill loss | `ceil(18 x days / maximum days)` | [jail](crime/jail.md) |
| Speech check values | Listed on the page | [speech checks](dialogue/speech-checks.md) |
| Perk sky camera vectors and turn speed | OpenSky's numbers | [perk sky](ui/perk-sky.md) |
| Inventory count step | 10 for up and down | [inventory menu](ui/inventory-menu.md) |
| Tab of a carried light (torch) | Misc | [inventory menu](ui/inventory-menu.md) |
| When the skills menu text fades in | As the menu opens, with the camera rise | [perk sky](ui/perk-sky.md) |
| `GetGoldValue` for a non-item | -1 | [inventory state](items/inventory-state.md) |
| Level-up notice repeat | The 5 minutes between two notices count unpaused play time | [skill advancement](progression/skill-advancement.md) |
| Kill stat of an actor | Its `ActorType*` keywords on the race or the base pick the stats; one kill can raise two | [statistics](progression/statistics.md) |
| Potions Mixed per brew | One per brew, whatever number of potions it makes | [statistics](progression/statistics.md) |
| Skill Increases from training | Training counts, one per level the skill rises | [statistics](progression/statistics.md) |
| Books Read | A note counts, and only the first reading of each book counts | [statistics](progression/statistics.md) |
| Spells Learned | Only a spell tome counts, not a spell a script adds | [statistics](progression/statistics.md) |
| Gold Found | Only gold taken from the world, a container, or a body | [statistics](progression/statistics.md) |
| Chests Looted | Every opening of a container counts, a sack or a barrel too | [statistics](progression/statistics.md) |
| Ingredients Harvested | One per ingredient a harvest gives, so a perk that doubles the harvest doubles the count | [statistics](progression/statistics.md) |
| Dungeons Cleared | Every location that clears counts, by its last boss or by `Location.SetCleared` | [statistics](progression/statistics.md) |

## World, time, and sound

| Value or rule | OpenSky's choice | Page |
| --- | --- | --- |
| Under-the-world placement | A spot with a surface above it and no ground within 4,096 units below stands on the surface above | [player camera](camera/player-camera.md) |
| `ADDN` node index order | Nodes join the index table in load-order FormID order, as the record order in the plugins is not kept | [visual effects](rendering/visual-effects-records.md#node-index-table) |
| New game start hour | Midnight | [game clock](world/game-clock.md) |
| Launcher start places | Map markers of type City, Town, Settlement, Orc Stronghold, the nine hold Capitol types, Raven Rock, and Tel Mithryn | [main menu](ui/main-menu.md#new-game-at-a-chosen-place) |
| Time scale ceiling | 10,000 | [game clock](world/game-clock.md) |
| A child worldspace's place on its parent's map | Position ÷ the `ONAM` scale, plus the `ONAM` offset | [world map](../skyrim/ui/world-map.md#the-player-marker) |
| Largest loaded cell grid | 10 rings (`uGridsToLoad` 21) | [cell streaming](world/cell-streaming.md) |
| Sound purge ring | One ring past the loaded grid | [audio](audio/audio.md) |
| Global float to integer | Rounding, not truncation | [global variables](scripting/global-variables.md) |
| Weather global chance | A global that resolves replaces the entry's chance | [weather](sky/weather.md) |
| Wind speed unit and one setting's meaning | Guesses from xEdit and the name | [weather](sky/weather.md) |
| Weather global meaning | OpenSky's reading | [weather format](sky/weather-records.md) |
| Location tie rule | Inferred | [locations](world/locations.md) |
| Terrain with no height | No guessed height | [terrain](world/terrain.md) |
| Swim jump at rest | A jump counts as at the surface up to submersion 0.71, as a resting swimmer sinks just past 0.7 | [ground and water](physics/ground-and-water-contact.md#swimming-depth) |
| Current push speed cap | The swim speed while swimming, else the run speed | [water physics](../skyrim/physics/water-physics.md#actors-in-a-current) |
| Cell water box floor | The lowest land height of the cell; 4096 units deep without land | [water physics](../skyrim/physics/water-physics.md#where-the-boxes-come-from) |
| Shaped current positions | Read as Havok units | [water physics](../skyrim/physics/water-physics.md#current-lists) |
| World sound roll interval | OpenSky's interval | [world sounds](audio/world-sfx.md) |
| Music above a region | Not confirmed | [music](audio/music.md) |
| Shortest time a loading screen shows | 1.5 s; the game shows it as long as the load takes, and OpenSky's loads are faster | [loading screens](ui/loading-screens.md#timeline) |
| When a load door's fade starts | At the use key; the game waits for the door graph's "Open" event | [doors](../skyrim/world/doors.md#the-load-door-fade) |
| Loading screen light falloff | 1, as a `LIGH` record with none | [loading screens](ui/loading-screens.md) |
| Loading screen arrow keys | The stick at full tilt while held | [loading screens](ui/loading-screens.md) |
| Longest frame a loading screen turn counts | 0.1 s | [loading screens](ui/loading-screens.md) |
| Longest wait for the cell build behind a door | 60 s; then the transition counts as failed | [loading screens](ui/loading-screens.md#timeline) |
| Longest wait for the start area under a load or new-game cover | 90 s | [loading screens](ui/loading-screens.md) |
| Notification timing | Limit of 3 at once | [messages](ui/messages.md) |
| Movie colour matrix | BT.601; the only vanilla movie is grey, so it cannot tell BT.601 from BT.709 | [movies](ui/movies.md#drawing) |
| Race menu head look stick | The right stick; a push under 0.1 counts as centred and keeps the look; mouse motion in view points | [race menu](ui/race-menu.md) |
| Custom marker aim and questions | 5% of the map camera height; the question order | [world map](ui/world-map.md#custom-marker) |
| Speaker matrix on two speakers | Centre and surrounds add at -3 dB, LFE dropped, the mono row only | [sound output](audio/sound-output-reverb.md#output-model-mapping) |
| Special music triggers | Level up with the notice, cleared with the notice, death when the player dies | [music](audio/music.md#special-music) |
| Fast travel walk speed fallback | 80 units per second when no movement type gives one | [world map](ui/world-map.md) |
| Convex radius corners | A box, hull, or cylinder grows by its convex radius with sharp edges and corners, where Havok rounds them | [NIF collision](rendering/nif-collision.md#convex-radius) |
| Cylinder convex radius | The radius widens the wall and lengthens both ends, as for the other convex shapes | [NIF collision](rendering/nif-collision.md#convex-radius) |

## Rendering

The rendering values are on their own page: [unverified rendering values](rendering/unverified-values.md).

## Scripts and saves

| Value or rule | OpenSky's choice | Page |
| --- | --- | --- |
| Papyrus VM edge cases | Case, duplicate names, calls on `None`, failed casts | [Papyrus VM](scripting/papyrus-vm.md) |
| `.ess` export fields | Listed as not confirmed | [ESS export](saves/ess-export.md) |
| Save Papyrus file version | Not confirmed | [ESS Papyrus](saves/ess-papyrus.md) |
| Save lock flag bit 0x01 | Meaning not confirmed | [locks](world/locks.md) |
| Start-game pass order | By load-order FormID, for the game's data order | [story manager](quests/story-manager.md#start-game-pass) |
| Input device for prompts | Not confirmed | [AS2 input](ui/as2-input.md) |
| Gamepad look sensitivity | The default sensitivity at the middle of OpenSky's Look Sensitivity slider, scaled with it, kept inside the game's range | [AS2 input](../skyrim/ui/as2-input.md#gamepads-in-the-world) |
| Auto-Move end | Pressing Auto-Move again, Forward, or Back ends it | [control map](../skyrim/formats/controlmap.md#the-controls-list) |
| Mouse button art | Mouse button `n` (0 the left) shows `Mouse<n+1>` | [control map](../skyrim/formats/controlmap.md#the-controls-list) |
| Inventory menu callbacks | Two not confirmed | [inventory menu](ui/inventory-menu.md) |
| Topic row prompt of a shared `INFO` | Own `RNAM`, else the shared target's | [dialogue](dialogue/runtime.md) |
| Follower's best weapon before it draws with the player | The highest combat base score, with no distance term | [follower commands](ai/follower-commands.md#drawn-weapon) |
| Follower place after a load door | 64 units apart beside the player | [follower commands](ai/follower-commands.md#load-doors) |
| External alias and the dead and disabled flags | "Allow Dead" and "Allow Disabled" do not apply | [quest state](quests/state.md#what-does-not-fill-yet) |
| Projectile model facing and lights | `PROJ` model +Y along the velocity; flight light at full colour; muzzle flash light fades linearly over the flash duration | [spell delivery](magic/spell-delivery.md#what-a-projectile-shows) |
| Explosion light and impact | `EXPL` light for 2 s, fading linearly; impact data set played on no material | [explosions](combat/explosions.md#runtime) |
| Casting light position | In front of the caster's eye, where a held Light spell floats | [spellcasting](magic/spellcasting.md) |
| Creature loop reach and count | Loops play for the nearest 8 actors within 3000 units | [creature sounds](audio/actor-sounds.md#loops) |
| Creature conscious loop state | Stops while the actor is unconscious | [creature sounds](audio/actor-sounds.md#loops) |
| Music and dialogue duck levels | Music falls to 0.4 and `SFDC`/`NDSC` sounds to 0.5 in a conversation; `SFDC`/`NDSC` fade over the music seconds | [sound mix](../skyrim/audio/sound-mix.md#what-a-category-does) |
| Sound rumble bus level | The sum of each sound's `LNAM` send times its heard level, master volume included | [sound mix](audio/sound-mix.md#rumble) |
| Weapon rumble timing | Every blow the player's weapon lands | [sound mix](audio/sound-mix.md#rumble) |
| Body collision sound | A speed loss of 150 units/s is a hit; level 0.25 to 1 up to a loss of 800; 15 quiet steps | [impulses](physics/impulses.md) |
| Tree clock start | Each tree starts its leaf clock at a point in the 66.7 s swell picked from its position | [trees](world/trees.md#opensky-and-the-game) |
| Tree bone direction | A bone points from the tree origin to its pivot, flat; each bone turns alone, not with its parent | [trees](world/trees.md#opensky-and-the-game) |
| Tree bone offset | Each bone adds a clock offset in 0 to 66.7 s picked from its index | [trees](world/trees.md#opensky-and-the-game) |
| Snow subsurface fog | The pass takes each tap's fog out with the centre pixel's fog amount | [terrain](../skyrim/world/terrain.md#snow-subsurface) |
| Skin decal projection depth | The box reaches as far in front of and behind the decal as its widest half side | [decals](rendering/decals.md#skin-decals) |
| Skin decal bone | The body bone with the nearest origin to the hit; weapon, shield, quiver, camera, magic, arrow, and root nodes skipped | [decals](rendering/decals.md#skin-decals) |
| Static idle random roll | 12 steps, rolled when the idle is chosen, for an actor that runs no graph | [idle runtime](animation/idle-runtime.md#playback) |
| Line speaker and listener idles | Both start with the line, without the idles' own conditions | [scenes](../skyrim/dialogue/scenes.md#idles) |
| Package idle list | Plays only while the actor stands still and has no marker | [idle runtime](../skyrim/animation/idle-runtime.md#package-idles) |
| Clip playing backwards | Outside ping-pong mode, it raises no triggers and no annotations | [behaviour clips](animation/behavior-clips.md#clips) |
| Player shove efficiency | 0.175 of the player's momentum, before the game's mass and layer factor | [dynamic bodies](physics/dynamic-bodies.md#the-players-shove) |
| Contact warm start | A contact within 2 units of last substep's starts with 90% of its impulse; passes alternate direction | [dynamic contacts](physics/dynamic-narrowphase.md#warm-starting) |
| Swim settle | A rising swimmer stops at the 10-unit rest depth; above it, gravity pulls the float point back down | [walk mode](world/walk-mode.md#gaits-jump-and-swim) |
| Swim breadcrumb trail | A point every 128 units, the last 64 kept; joined within 1,024 units, serves targets within 512 of its end | [navigation](ai/navigation.md#swimming-after-the-player) |
| Already-known tome notice | `sAlreadyKnown`, a space, the spell name, and a full stop | [spellcasting](magic/spellcasting.md#reading-a-tome) |
| Alchemy craft button | Shown with two or more chosen ingredients, whether or not they share an effect | [crafting](ui/crafting-menu.md#buttons-and-questions) |
| Load door name | Interior: the far cell's `FULL`; exterior: the worldspace's `FULL`, never the cell's | [interaction](../skyrim/world/doors.md#load-doors) |
| Menu controller count | One controller, GFx's default, whatever is connected | [AS2 input](ui/as2-input.md#who-sets-the-focus) |
| Tween camera turn direction | Skills turns the view up, Magic left, Items right, and Map down, as the entries sit | [Tween menu](ui/tween-menu.md#camera) |
| Installed Content list | Always the seven-entry `HMCC` list, never the Anniversary Edition `HMAE` one | [system menu](ui/system-menu.md#help-and-installed-content) |
| Spell card effect lines | Each shown effect's description, joined with one space | [magic](ui/magic-menu.md#magic-menu) |
| Spell card `castTime` | 1 for a spell that is not concentration; the movie only tests for 0 | [magic](ui/magic-menu.md#magic-menu) |
| Loading screen image space | A loading screen draws through `LSIS`, as the main menu does; the name says so, but only the main menu was read. The world's modifiers and screen fade are left out | [loading screens](ui/loading-screens.md) |
| Favourite tie | Two forms used as often: the one used last wins; the game leaves the order open | [general stats](progression/statistics.md) |
| Favourite weapon uses | Each melee swing and bow or crossbow shot; staves and scrolls do not count | [general stats](progression/statistics.md) |
| Shouts Learned | A taught word counts for a shout the player could not use before; the game's "adds a shout" check is read that way | [general stats](progression/statistics.md) |
| Conversation scene meeting | A meeting no scene asks for in 2 s ends | [scenes](dialogue/conversation-scenes.md) |
| Scene line facing | The neck cannot reach a target past `fTrackXY`; a speaker that sits or cannot turn starts its line at once | [scenes](dialogue/conversation-scenes.md) |
| Dodge limit | A fighter dodges at any threat score above 0; the game's limit is not known | [danger avoidance](ai/danger-avoidance.md) |
| Dodge move speed | 370 units a second times the move of a sidestep for every actor | [danger avoidance](ai/danger-avoidance.md) |
| Avoid Threat Chance default | 0.2 for a combat style that leaves the value out | [danger avoidance](ai/danger-avoidance.md) |
| Auto-aim window axis | The window is measured against the screen height on both axes | [combat assist](combat/assist.md#in-opensky) |
| Aggro warning line | An actor that warns by its aggro radius says a line of the Trespass subtype | [combat behavior](ai/aggro-radius.md) |
| NPC weapon draw time | An NPC takes 0.5 s to draw and 0.5 s to sheathe; the game times both by the clips. A graph that reports `IsEquipping` holds the draw at most 2 s longer | [condition functions](scripting/condition-functions-world.md#combat-actions) |
| Follower command busy wait | A follower that cannot start its walk is asked again for 10 s, then the order ends | [follower commands](ai/follower-commands.md) |
| Melee magnetism signs and look scale | Both terms turn toward the target; the look input is the frame's view turn, scaled by a turn speed of 2π rad/s; an object counts within 192 units | [combat assist](combat/assist.md#in-opensky) |
| Alarm flee distance | An NPC criminal that a guard answers runs 2000 units straight away from the guard, along the ground | [crime reports](../skyrim/crime/reports.md) |
| Bribe cost text | `<BribeCost>` shows the bribe amount rounded down to whole gold, as `Actor.GetBribeAmount` returns an integer | [dialogue menu](../skyrim/ui/dialogue-menu.md#text) |
| Dialogue edge look speed unit | `fPCDialogueLookSpeed` 10 is read as 10 pointer points of look input per 1/60 s | [dialogue camera](camera/dialogue.md) |
| When an explosion points almost straight down | Its unit direction has a z below -0.95 | [explosions](../skyrim/combat/explosions.md#damage) |
| Explosion line of sight width | A sphere of radius 1 swept from the start to the actor | [explosions](../skyrim/combat/explosions.md#damage) |
| Stage debris force | A destruction stage throws its debris with a force of 100 | [destruction](../skyrim/scripting/papyrus-destruction.md#in-the-game) |
| Ignore External Damage hold | Damage that is not forced leaves the health 0.001 percent above the flagged stage | [destruction](../skyrim/scripting/papyrus-destruction.md#in-the-game) |
| Wider kill cam target search | With no aim help target, an actor counts when the aim line passes within its capsule radius plus 32 units | [kill cam](../skyrim/camera/kill-cam.md#bow-and-spell-kill-cams-in-the-game) |
| Physics impact reach on objects | A fast body checks the destructible objects whose origin is within its bounding radius plus 128 units | [destruction](scripting/papyrus-destruction.md) |
| Placed explosion object rotation | Pitch tips it along the flight's rise and the heading turns clockwise from north to the flight; there is no roll | [explosions](../skyrim/combat/explosions.md) |
| Placed explosion object owner | The crime owner of the explosion's source: the destroyed reference, or else the shooter | [explosions](../skyrim/combat/explosions.md) |
| Stage explosion offset | A uniform random direction, times a uniform random share of the bound radius | [destruction](../skyrim/scripting/papyrus-destruction.md#in-the-game) |
| Spell kill cam damage | The release check sums the spell's harmful Health value modifiers, before resistance | [kill cam](../skyrim/camera/kill-cam.md#bow-and-spell-kill-cams-in-the-game) |
| Damage stage node range | A `BSDamageStage` node shows from its minimum to its maximum stage, both included | [NIF](rendering/nif.md) |
| Enchanting slider opening | The magnitude slider opens when a weapon base is chosen while a weapon is chosen | [enchanting](items/enchanting.md#enchanting-menu) |
| Enchanting slider base | With two bases, the slider's maximum comes from the first base's first effect | [enchanting](../skyrim/items/enchanting.md#the-magnitude-slider-in-the-game) |
| Made apparel cost | A made apparel enchantment stores the weapon cost formula at the soul's share of the maximum, for its value | [enchanting](../skyrim/items/enchanting.md#the-magnitude-slider-in-the-game) |
| Enchanting spell cost tab | `Mod Spell Cost` on an enchantment base binds the base to the spell tab | [enchanting](../skyrim/items/enchanting.md#the-magnitude-slider-in-the-game) |
| Made value and temper | A tempered copy's value multiplier applies after a made enchantment's worth is added | [enchanting](../skyrim/items/enchanting.md#the-magnitude-slider-in-the-game) |
| Vendor stock order | A buy takes the chest's copies before the vendor's own, and a sale pays from the chest's gold first | [vendor factions](../skyrim/items/vendor-factions.md#stock-gold-and-what-a-vendor-takes-in-the-game) |
| Barter without a vendor faction | The vendor's side of the menu is empty | [vendor factions](items/vendor-factions.md#offers-services) |
| Vendor choice wait | The 20 s between two tries count unpaused time | [vendor factions](items/vendor-factions.md#offers-services) |
| Vendor's worn items | The vendor's own side leaves out the items it wears | [vendor factions](../skyrim/items/vendor-factions.md#stock-gold-and-what-a-vendor-takes-in-the-game) |
| Copy row stolen count | A row per copy counts the stolen copies from the plainest row up | [item copies](items/item-copies.md) |
| Weapon attack loop end | The `WEAP` `NAM7` loop stops on the `attackStop` animation event | [item records](items/item-records.md) |
| Attack set choice | The attack travel reads the first animation set whose hand type ranges hold and that lists attacks | [attack data](combat/attack-data.md) |
| Towing horse and actors | A horse that tows a cart meets other actors as solid upright capsules from 64 units below to 256 above its feet, and does not steer round them | [opening cart ride](world/opening-cart-ride.md#tullius-at-the-gate) |
| Body radii timing | The range gate adds both radii at every combat step, not only after the first equipment choice | [attack data](combat/attack-data.md) |
| Stalled NPC shot | A shot whose graph has not loosed it 20 s after its draw started is dropped, so the archer can attack again | [archery](combat/archery.md#npc-archers) |
| Cone ripple strength | A cone's water ripple of size s is a ring of strength s ÷ 100, at most 1 | [spell delivery](magic/spell-delivery.md) |
| Rune aim direction | A rune is aimed along the camera's direction from the casting hand, not the character's heading and pitch | [spell delivery](magic/spell-delivery.md) |
| Placed hazard first test | A placed hazard tests the actors inside as soon as it is placed, then once per target interval | [traps](physics/traps.md#hazards) |
| Placed hazard caster | The `HAZD` record stands in for the temporary caster of a placed hazard's spell | [traps](physics/traps.md#hazards) |
| Hazard ground ray | Flag `0x10` drops a hazard along a ray from 32 units above it down to 4096 units | [traps](physics/traps.md#hazards) |
| Debris ground reach | A physics debris piece falls to the ground within 4096 units below its spawn point, and stays there | [explosions](combat/explosions.md#runtime) |
| Kill cam actor middle | An actor's middle, for a shot's target percent, is half its capsule height above its feet | [kill cam](camera/kill-cam.md#playing-a-shot) |
| Kill cam near target point | The near target distance is measured to the target's chest, not to a chosen body part | [kill cam](camera/kill-cam.md#playing-a-shot) |
| Kill cam early end | A shot that ends early, at its aim point or near the target, still plays its min time | [kill cam](camera/kill-cam.md#playing-a-shot) |
| Face-caster art roll | The art's +X is world +Y crossed with its +Z (world +X when +Z runs along Y) | [art objects](magic/art-objects.md) |
| Screen-space reflection details | The history weight is scaled by 0.8, the intensity; the specular strength is the largest channel of the specular colour; the edge fade is taken per axis, `(1 - x²)(1 - y²)`; the ray uses the normal rebuilt from the depth | [post effects](rendering/post-effects.md#screen-space-reflections) |
| Sun visibility above its target | When the sun's visibility is above a new, lower target, it falls toward it at the same 4 per second it rises | [celestial sky](../skyrim/sky/celestial-sky.md#sizes) |
| NPC door point | A walker uses a load door from the arrival marker in front of it, which the far door's `XTEL` names, not from the door reference, which often stands in a wall | [NPC door travel](ai/npc-door-travel.md#in-opensky) |
| Velocity-obstacle details | An obstacle's radius is its capsule radius, at least 16; equal movers give way by object ID; the edge horizon is 1 s; the goal circle is 12 units; an open edge counts within 128 units of height | [navigation](ai/navigation.md#blocked-walks) |
| `EFSH` flags word missing | A `DATA` too short to hold the flags word reads it as 0 before the legacy rule | [effect shaders](../skyrim/formats/effect-shaders.md#data) |
| Script unequip of a locked item | `UnequipItem` from a script takes off an item equipped with prevent removal, and clears the lock | [armour](../skyrim/formats/armor.md#equip-rule) |
| Newly active master's place | A master that joins only because another plugin needs it, and is not a master file, goes at the end of the list | [load order](core/plugins-txt.md#plugin-masters) |
| Backward navmesh search | The search back from the goal uses the same links in reverse, and a door becomes its far door | [navmesh](../skyrim/formats/navmesh.md#how-the-game-uses-an-entry) |
| Held weapon membrane | A weapon enchantment shader covers every held weapon model of the actor, not only the enchanted one | [effect shaders](../skyrim/formats/effect-shaders.md#weapon-enchantment-target) |
| Missing water multiplier | A weather of form version 36 or above without `NAM0` component 14 multiplies the water by white; a `VTXT` grass share becomes a byte by truncating `share x 255` | [weather records](../skyrim/formats/weather.md#nam0-colors), [grass](../skyrim/world/grass.md#texture-shares) |
