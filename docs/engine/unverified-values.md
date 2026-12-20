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
and its sources, so it can be checked later against the [reference game](../tools/reference-game.md).

## How to use this page

- A change that adds a value without a source adds a row here, and marks the value on its own
  page as OpenSky's choice.
- A row whose value is then confirmed is removed. The source goes on the subsystem page.
- A value that differs from the game, once measured, becomes a `gap` issue (`AGENTS.md`), and
  its row is removed. The page then gives the game's value.

## Combat

The combat values are on their own page: [unverified combat values](unverified-combat-values.md).

## Magic

| Value or rule | OpenSky's choice | Page |
| --- | --- | --- |
| Actor splash size | The capsule's centre height × the actor's scale stands in for the radius of the actor's 3D world bound; the player uses the standard capsule in both views | [walk mode](walk-mode.md#other-water-reactions) |
| Alpha-0 hit areas | An alpha-0 clip with its own mouse handler catches the pointer; nothing inside an alpha-0 subtree does | [AS2 input](as2-input.md) |
| Decal parallax | Plain parallax moves the decal texture by (height × 0.08 − 0.04) along the view; parallax occlusion reaches 0.04 × the `DODT` parallax scale deep | [decals](../rendering/decals.md#where-opensky-differs) |
| Light shadow LOD factor | The factor in the shadow distance cut is 1 | [shadows](../rendering/shadows.md#what-opensky-draws) |
| Menus that blur the world | The Tween, inventory, and magic menus hold the `IMID` modifier; other menus do not | [Tween menu](tween-menu.md#blur) |
| Shout card recharge | The recovery time of the last unlocked word, or the first word with none unlocked, times Shout Recovery Mult | [magic](magic.md#magic-menu) |
| Magic menu tab order | Schools as Alteration, Illusion, Destruction, Conjuration, Restoration, then shouts, powers, active effects | [magic](magic.md#magic-menu) |
| Ward power cap | `strongest ward x (base + mult x Restoration)`, so 1.3 x the stronger ward | [magic archetypes](magic-archetypes.md) |
| Ward charge-up | A straight line over one second | [magic archetypes](magic-archetypes.md) |
| Ward order | A ward applies before absorption | [spell delivery](spell-delivery.md) |
| Ward charge rate and break stagger | OpenSky's numbers | [spell delivery](spell-delivery.md) |
| Area and range cost terms | Area: `1 + mult x area`; range: a multiplier on aimed and target spells | [spellcasting](spellcasting.md) |
| Staffs | Right hand only; whether the staff graph raises the cast event is not confirmed | [spellcasting](spellcasting.md) |
| Light and other spell radii | OpenSky's radius | [magic archetypes](magic-archetypes.md) |
| Telekinesis hold distance and throw speed | OpenSky's numbers | [magic archetypes](magic-archetypes.md) |
| Paralysis ragdoll speed scale | OpenSky's scale | [magic archetypes](magic-archetypes.md) |
| Shout times | How `fShoutTime1` and `fShoutTime2` are used | [shouts](shouts.md) |
| Favour test crime value | The bounty the crime would cost, for every kind but theft and a werewolf transformation | [Crime](crime.md) |

## Actors, AI, and detection

| Value or rule | OpenSky's choice | Page |
| --- | --- | --- |
| Update bands | Every frame to 1,024 units, 30 a second to 2,048, 15 a second to 6,144, 5 a second further | [update bands](update-bands.md#the-bands) |
| Far NPC movement | Waits at most 1/15 s; walk steps of 1/60 s in the `near` band and 1/30 s further out | [update bands](update-bands.md#systems-that-use-the-bands) |
| Far perception observers | Built again in the update bands, measured from the player | [update bands](update-bands.md#systems-that-use-the-bands) |
| Encumbrance slowdown | Worn armour weight after perks, `fMoveWeightMin` 0, `SpeedMult` / 100 after it | [walk mode](walk-mode.md#speed) |
| Fast walk and jog speed | The two interpolation settings, not a fixed 0.25 and 0.5 | [walk mode](walk-mode.md#speed) |
| Detection constants | Twelve values, such as a 90-degree half view cone | [detection constants](detection-constants.md#openskys-own-constants) |
| Crouch visual factor and light level scale | 0.5; one luminance unit is level 100 | [detection](detection.md) |
| `GetLightLevel` scale | Light level times 100 | [actor natives](papyrus-actor-natives.md) |
| Horse sprint drain and HUD | The player's sprint drain at no worn weight; the stamina meter shows the horse's stamina | [riding](riding.md#sprint-and-stamina) |
| Head tracking | Angles in degrees; behind angle and neck share | [head tracking](head-tracking.md) |
| Face morph settings | Units read as seconds; eye offsets as radians | [face morphs](face-morphs.md) |
| Navigation | 512-unit gait rule | [navigation](navigation.md) |
| Static-pathing patrol | Points every 128 units along the curve; the closest-point distance on the ground plane; a long body steers with its end radius; a walk that cannot start is sent again | [static-pathing patrols](static-pathing-patrols.md#in-opensky) |
| Package departure grace | An actor missing from the resident cells keeps its package for 1 s and 120 frames | [package schedules](package-schedules.md#walking-into-another-cell) |
| Long body pivot | A capsule of radius 18 under the centre, up to the body capsule, with the probe height as its step height | [character shapes](character-shapes.md#long-bodies) |
| `GetCurrentAIProcedure` of procedures not measured | -1 | [world condition functions](condition-functions-world.md#packages) |
| Package fallback on a blocked path | A guess at the game's rule | [package schedules](package-schedules.md) |
| Package steps in one call | 16 deep per actor; a deeper result waits for the next tick | [package schedules](package-schedules.md#procedure-tree) |
| Scene package wait | A scene does not wait forever on its package | [scenes](scenes.md) |
| Conversation scene gap | Starts when the conversation ends | [scenes](conversation-scenes.md) |
| Conversation scene meeting | Begins when both partners have a loaded body, at any distance | [scenes](conversation-scenes.md) |
| Random conversation answer wait | 2 s for the scene of a started quest to take the speaker | [random conversations](random-conversations.md#where-opensky-differs) |
| Social look and reaction timing | A look lasts 10 s; a walker moves 5 units a second; watchers and finders are searched once a second | [random conversations](random-conversations.md#where-opensky-differs) |
| Body finder walk limit | A finder gives up its walk after 30 s | [random conversations](random-conversations.md#where-opensky-differs) |
| Sandbox Allow Conversation default | On when the package sets no value | [sandbox](sandbox.md) |
| Idle line search miss | The NPC waits the idle-line window before it searches again | [dialogue](dialogue.md) |
| Follower commands | 0.5 s wait; acts at 128 units | [follower commands](follower-commands.md) |
| Assault alarm member | The resident member nearest the player | [guard response](guard-response.md) |
| Default `NAM7` weight | 50 | [actor resolution](actor-resolution.md) |
| Combat weapon choice | Picked once, not scored again in a fight | [actor resolution](actor-resolution.md) |
| Idle naming and entry side rules | Read from names seen on the install | [idle runtime](idle-runtime.md) |
| Hearing range of a combat detection line | 4096 units from the player | [combat detection dialogue](combat-detection-dialogue.md#in-opensky) |
| Furniture rotation | Reset on standing up | [furniture](furniture.md) |
| Height limit for arriving at furniture | 128 units | [furniture](furniture.md#arriving-at-the-seat) |
| Longest wait for the turn to a seat's heading | 3 s, then the actor sits | [furniture](furniture.md#arriving-at-the-seat) |
| A kept seat with no next package | The actor gets up on the next package pass | [furniture](furniture.md#sitting-down-and-standing-up) |
| Weapon change while drawn | Sheathe the old hand, then draw the new one | [combat graph names](combat-graph-names.md) |
| Vehicle trailer and gait clips | An approximation of the game | [vehicles](vehicles.md) |
| Cart tow line | Wheel friction of half of gravity on a free cart; front axle swing 7 rad/s at damping 0.5. The play of 8 units is the lag seen in the game | [vehicles](vehicles.md#towing) |
| When a towed cart counts as standing | Speed under 1 unit/s and front axle swing under 0.01 rad/s for 0.5 s, behind a hitch that has not moved | [vehicles](vehicles.md#where-opensky-differs) |
| Dragon animation | A guess; its graph does not run | [actor animation](actor-animation.md) |
| Dragon flight steering | The dragon steers at the curve point 0.25 s of flight ahead; an orbit curve takes 6 points 45 degrees apart; after the fly stop it moves straight to the landing point, at no less than 300 units per second | [dragon flight](dragon-flight.md#where-opensky-differs) |
| Dragon rider target lock | The candidates are taken nearest first; a lock that moves ends the attack order; the notification text is "No target in range."; Switch Target looks 60 degrees | [combat assist](combat-assist.md#in-opensky) |
| Dismount without race data | 50 units left of the saddle, 65 up | [riding](riding.md#mounting-and-dismounting) |
| Mount or dismount without its end event | Ends after 8 s, or 45 s for an NPC mounting a flying mount; the game has no limit | [riding](riding.md#mounting-and-dismounting) |
| Driven actor stands still | Below 0.5 units per second | [riding](riding.md) |
| Follower without a Morality value | Morality 3: commits no crime | [package schedules](package-schedules.md) |
| Package line time | 3 s for a line with no voice length | [package schedules](package-schedules.md) |
| Aim and light points on a body | A spell aims at the capsule's middle; detection reads light at half the eye height | [detection](detection.md) |
| Starting third-person zoom | A new game starts the zoom where the camera sits at the old fixed framing distance, about 167 units | [player camera](player-camera.md#camera-modes) |
| First-person spring fade speed | The 500 units a second is measured across the ground, so the vertical snap of a step up keeps its trail | [player camera](player-camera.md) |
| Cart tilt lag | The towed cart's up axis trails the ground plane under its wheels with a 0.2 s time constant, the middle of the docs' 0.1 to 0.3 s estimate | [camera on a vehicle](vehicle-camera.md#where-opensky-differs) |
| Trigger event order across volumes | On one frame, enters from all volumes go before leaves | [trigger volumes](trigger-volumes.md#enter-and-leave) |
| Wheel climb limit | A towed cart's wheel probe starts at most 64 units above last frame's wheel plane | [cart tow rig](cart-tow-rig.md#what-opensky-follows) |
| Wheel hull corners | Each wheel hull has 36 corners, with a corner under the hinge when the cart is linked | [camera on a vehicle](vehicle-camera.md#where-opensky-differs) |
| Seated look rate | A seated player's yaw offset turns at the free look's rate | [camera on a vehicle](vehicle-camera.md#where-opensky-differs) |

## Animation graphs

| Value or rule | OpenSky's choice | Page |
| --- | --- | --- |
| Spine `Pitch` sign and `TargetLocation` distance | Not checked against the game | [actor state graph](actor-state-graph.md) |
| Actor graph update order | OpenSky's order | [actor state graph](actor-state-graph.md) |
| Damped graph variables | OpenSky's blend and damping rates | [actor state graph](actor-state-graph.md) |
| Drunk state in a save | Not confirmed | [actor state graph](actor-state-graph.md) |
| Player attack timing during an attack | The values read at rest, every step | [actor state graph](actor-state-graph.md#attack-timing) |
| `IsInCastState` on the player | 1 while either hand casts | [actor state graph](actor-state-graph.md#variables-left-unwritten) |
| Additive clip order | OpenSky's order | [behaviour runtime](behavior-runtime.md) |
| Two clip rules | Not confirmed | [behaviour clips](behavior-clips.md) |
| Animation and skeleton split | A guess from the objects | [HKX behaviour](../formats/hkx-behavior.md) |
| Paired idle and kill-move test | An `IDLE` event starting `pa_`, `pa_KillMove` | [paired animations](paired-animations.md) |
| Fall at an idle start | The player's graph hears no fall or landing on the step that raises an idle, because the idle may move the player | [paired animations](paired-animations.md#where-opensky-differs) |
| A graph that takes `PairEnd` | One that declares the event | [paired animations](paired-animations.md#ending-a-pair) |
| Paired animation time limit | 30 s while no synchronized clip stops; the game has no limit | [paired animations](paired-animations.md#ending-a-pair) |
| NaN in a clip track | Read as the part's identity | [animation](../formats/hka-animation.md) |
| State machine random seed | Seed `0x5EED` for every instance | [state machines](behavior-state-machines.md#transitions) |
| Pose matching frame heading | Removed about up before matching | [behaviour runtime](behavior-runtime.md#pose-matching) |
| Pose matching pelvis speed | Live pelvis travel per second, in model space | [behaviour runtime](behavior-runtime.md#pose-matching) |

## Items, crime, and progression

| Value or rule | OpenSky's choice | Page |
| --- | --- | --- |
| 3D book lights | Falloff exponent 1, and no ambient or sun light in the book scene beside the two book lights | [books](books.md#placement-and-lights) |
| Equip icon of a two-handed weapon | `ES_RIGHT_EQUIPPED`, the right-hand icon | [inventory menu](inventory-menu.md#list-data) |
| Quest items in jail | They stay on the player in every stay; a real jail hides them from the inventory menu | [jail](jail.md#the-two-parameters-in-the-game) |
| Lockpick widening per broken pick | Counts the picks broken on the open lock only | [locks](locks.md) |
| Ingredient use settings | Not read: the install adds 0 uses, so no effect is ever taught | [alchemy](alchemy.md) |
| Tempering skill use | Condition gain from `fHealthDataValue1`, one step per level | [crafting](crafting.md) |
| Made enchantment default name | The base names joined by ` + ` when the player gives none | [enchanting](enchanting.md#enchanting-menu) |
| Forge tab of each material keyword | Iron banded, steel plate, scaled, Stormcloak, dragonplate, dragonscale, and dragonbone as listed; other materials, such as silver and the Dawnguard sets, go under Misc | [crafting](crafting.md#crafting-menu) |
| Lock with no `XLOC` | Level 1 when Papyrus locks it | [locks](locks.md) |
| Lockpick turn and return speed | 1.5 turns a second, return speed 3 | [locks](locks.md) |
| Quest items | Marked per base form, not per reference | [inventory menu](inventory-menu.md) |
| Sell price cap | `fBarterSellMax` 0.95 from the CK settings list; no plugin sets it | [barter](barter.md) |
| Barter shown price | The movie's use of the multipliers is a guess | [barter](barter.md) |
| Alchemy value | Before or after perks is not confirmed | [alchemy](alchemy.md) |
| Werewolf first change | The bounty is counted per faction | [crime](crime.md) |
| Crime warning timer | OpenSky's reading of `fWarningTimer` | [crime](crime.md) |
| Jail skill loss | `ceil(18 x days / maximum days)` | [jail](jail.md) |
| Speech check values | Listed on the page | [speech checks](speech-checks.md) |
| Perk sky camera vectors and turn speed | OpenSky's numbers | [perk sky](perk-sky.md) |
| Inventory count step | 10 for up and down | [inventory menu](inventory-menu.md) |
| Tab of a carried light (torch) | Misc | [inventory menu](inventory-menu.md) |
| When the skills menu text fades in | As the menu opens, with the camera rise | [perk sky](perk-sky.md) |
| `GetGoldValue` for a non-item | -1 | [inventory state](inventory-state.md) |
| Kill stat of an actor | Its `ActorType*` keywords on the race or the base pick the stats; one kill can raise two | [statistics](statistics.md#how-opensky-counts) |
| Potions Mixed per brew | One per brew, whatever number of potions it makes | [statistics](statistics.md#how-opensky-counts) |
| Skill Increases from training | Training counts, one per level the skill rises | [statistics](statistics.md#how-opensky-counts) |
| Books Read | A note counts, and only the first reading of each book counts | [statistics](statistics.md#how-opensky-counts) |
| Spells Learned | Only a spell tome counts, not a spell a script adds | [statistics](statistics.md#how-opensky-counts) |
| Gold Found | Only gold taken from the world, a container, or a body | [statistics](statistics.md#how-opensky-counts) |
| Chests Looted | Every opening of a container counts, a sack or a barrel too | [statistics](statistics.md#how-opensky-counts) |
| Ingredients Harvested | One per ingredient a harvest gives, so a perk that doubles the harvest doubles the count | [statistics](statistics.md#how-opensky-counts) |
| Dungeons Cleared | Every location that clears counts, by its last boss or by `Location.SetCleared` | [statistics](statistics.md#how-opensky-counts) |

## World, time, and sound

| Value or rule | OpenSky's choice | Page |
| --- | --- | --- |
| Under-the-world placement | A spot with a surface above it and no ground within 4,096 units below stands on the surface above | [player camera](player-camera.md) |
| `ADDN` node index order | Nodes join the index table in load-order FormID order, as the record order in the plugins is not kept | [visual effects](../formats/visual-effects.md#node-index-table) |
| New game start hour | Midnight | [game clock](game-clock.md) |
| Launcher start places | Map markers of type City, Town, Settlement, Orc Stronghold, the nine hold Capitol types, Raven Rock, and Tel Mithryn | [main menu](main-menu.md#new-game-at-a-chosen-place) |
| Time scale ceiling | 10,000 | [game clock](game-clock.md) |
| Random door landing | 150 units along the target door's +Y axis, automatic doors too | [random doors](random-doors.md#in-opensky) |
| A child worldspace's place on its parent's map | Position ÷ the `ONAM` scale, plus the `ONAM` offset | [world map](world-map.md#the-player-marker) |
| Largest loaded cell grid | 10 rings (`uGridsToLoad` 21) | [cell streaming](cell-streaming.md) |
| Sound purge ring | One ring past the loaded grid | [audio](audio.md) |
| Global float to integer | Rounding, not truncation | [global variables](global-variables.md) |
| Weather global chance | A global that resolves replaces the entry's chance | [weather](weather.md) |
| Wind speed unit and one setting's meaning | Guesses from xEdit and the name | [weather](weather.md) |
| Weather global meaning | OpenSky's reading | [weather format](../formats/weather.md) |
| Location tie rule | Inferred | [locations](../formats/locations.md) |
| Terrain with no height | No guessed height | [terrain](terrain.md) |
| Swim jump at rest | A jump counts as at the surface up to submersion 0.71, as a resting swimmer sinks just past 0.7 | [ground and water](ground-and-water-contact.md#swimming-depth) |
| Current push speed cap | The swim speed while swimming, else the run speed | [water physics](water-physics.md#actors-in-a-current) |
| Cell water box floor | The lowest land height of the cell; 4096 units deep without land | [water physics](water-physics.md#where-the-boxes-come-from) |
| Shaped current positions | Read as Havok units | [water physics](water-physics.md#current-lists) |
| World sound roll interval | OpenSky's interval | [world sounds](world-sfx.md) |
| Music above a region | Not confirmed | [music](music.md) |
| Shortest time a loading screen shows | 1.5 s; the game shows it as long as the load takes, and OpenSky's loads are faster | [loading screens](loading-screens.md#timeline) |
| When a load door's fade starts | At the use key; the game waits for the door graph's "Open" event | [doors](doors.md#the-load-door-fade) |
| Loading screen light falloff | 1, as a `LIGH` record with none | [loading screens](loading-screens.md) |
| Loading screen arrow keys | The stick at full tilt while held | [loading screens](loading-screens.md) |
| Longest frame a loading screen turn counts | 0.1 s | [loading screens](loading-screens.md) |
| Longest wait for the start area under a load or new-game cover | 90 s | [loading screens](loading-screens.md) |
| Notification timing | Limit of 3 at once | [messages](messages.md) |
| Movie colour matrix | BT.601; the only vanilla movie is grey, so it cannot tell BT.601 from BT.709 | [movies](movies.md#drawing) |
| Race menu head look stick | The right stick; a push under 0.1 counts as centred and keeps the look; mouse motion in view points | [race menu](race-menu.md#in-opensky) |
| Custom marker aim and questions | 5% of the map camera height; the question order | [world map](world-map.md#custom-marker) |
| Speaker matrix on two speakers | Centre and surrounds add at -3 dB, LFE dropped, the mono row only | [sound output](../formats/sound-output-reverb.md#output-model-mapping) |
| Special music triggers | Level up with the notice, cleared with the notice, death when the player dies | [music](music.md#special-music) |
| Fast travel walk speed fallback | 80 units per second when no movement type gives one | [world map](world-map.md) |
| Convex radius corners | A box, hull, or cylinder grows by its convex radius with sharp edges and corners, where Havok rounds them | [NIF collision](../formats/nif-collision.md#convex-radius) |
| Cylinder convex radius | The radius widens the wall and lengthens both ends, as for the other convex shapes | [NIF collision](../formats/nif-collision.md#convex-radius) |

## Rendering

The rendering values are on their own page: [unverified rendering values](unverified-rendering-values.md).

## Scripts and saves

| Value or rule | OpenSky's choice | Page |
| --- | --- | --- |
| Papyrus VM edge cases | Case, duplicate names, calls on `None`, failed casts | [Papyrus VM](papyrus-vm.md) |
| `.ess` export fields | Listed as not confirmed | [ESS export](ess-export.md) |
| Save Papyrus file version | Not confirmed | [ESS Papyrus](../formats/ess-papyrus.md) |
| Save lock flag bit 0x01 | Meaning not confirmed | [locks](locks.md) |
| Start-game pass order | By load-order FormID, for the game's data order | [story manager](story-manager.md#start-game-pass) |
| Input device for prompts | Not confirmed | [AS2 input](as2-input.md) |
| Gamepad look sensitivity | The default sensitivity at the middle of OpenSky's Look Sensitivity slider, scaled with it, kept inside the game's range | [AS2 input](as2-input.md#gamepads-in-the-world) |
| Auto-Move end | Pressing Auto-Move again, Forward, or Back ends it | [control map](../formats/controlmap.md#the-controls-list) |
| Mouse button art | Mouse button `n` (0 the left) shows `Mouse<n+1>` | [control map](../formats/controlmap.md#the-controls-list) |
| Inventory menu callbacks | Two not confirmed | [inventory menu](inventory-menu.md) |
| Topic row prompt of a shared `INFO` | Own `RNAM`, else the shared target's | [dialogue](dialogue.md) |
| Follower place after a load door | 64 units apart beside the player | [follower commands](follower-commands.md#load-doors) |
| External alias and the dead and disabled flags | "Allow Dead" and "Allow Disabled" do not apply | [quest state](quest-state.md#what-does-not-fill-yet) |
| Projectile model facing and lights | `PROJ` model +Y along the velocity; flight light at full colour; muzzle flash light fades linearly over the flash duration | [spell delivery](spell-delivery.md#what-a-projectile-shows) |
| Explosion light and impact | `EXPL` light for 2 s, fading linearly; impact data set played on no material | [explosions](../formats/explosions.md#runtime) |
| Casting light position | In front of the caster's eye, where a held Light spell floats | [spellcasting](spellcasting.md) |
| Face-target aim point | The facing object's origin, an actor's feet | [visual effects](../rendering/visual-effects.md#where-effects-come-from) |
| Creature loop reach and count | Loops play for the nearest 8 actors within 3000 units | [creature sounds](actor-sounds.md#loops) |
| Creature conscious loop state | Stops while the actor is unconscious | [creature sounds](actor-sounds.md#loops) |
| Music and dialogue duck levels | Music falls to 0.4 and `SFDC`/`NDSC` sounds to 0.5 in a conversation; `SFDC`/`NDSC` fade over the music seconds | [sound mix](sound-mix.md#what-a-category-does) |
| Sound rumble bus level | The sum of each sound's `LNAM` send times its heard level, master volume included | [sound mix](sound-mix.md#rumble) |
| Weapon rumble timing | Every blow the player's weapon lands | [sound mix](sound-mix.md#rumble) |
| Body collision sound | A speed loss of 150 units/s is a hit; level 0.25 to 1 up to a loss of 800; 15 quiet steps | [impulses](impulses.md#collision-sounds) |
| Tree clock start | Each tree starts its leaf clock at a point in the 66.7 s swell picked from its position | [trees](../rendering/trees.md#opensky-and-the-game) |
| Tree bone direction | A bone points from the tree origin to its pivot, flat; each bone turns alone, not with its parent | [trees](../rendering/trees.md#opensky-and-the-game) |
| Tree bone offset | Each bone adds a clock offset in 0 to 66.7 s picked from its index | [trees](../rendering/trees.md#opensky-and-the-game) |
| Snow subsurface fog | The pass takes each tap's fog out with the centre pixel's fog amount | [terrain](terrain.md#snow-subsurface) |
| Skin decal projection depth | The box reaches as far in front of and behind the decal as its widest half side | [decals](../rendering/decals.md#skin-decals) |
| Skin decal bone | The body bone with the nearest origin to the hit; weapon, shield, quiver, camera, magic, arrow, and root nodes skipped | [decals](../rendering/decals.md#skin-decals) |
| Static idle random roll | 12 steps, rolled when the idle is chosen, for an actor that runs no graph | [idle runtime](idle-runtime.md#playback) |
| Line speaker and listener idles | Both start with the line, without the idles' own conditions | [scenes](scenes.md#idles) |
| Package idle list | Plays only while the actor stands still and has no marker | [idle runtime](idle-runtime.md#package-idles) |
| Player shove efficiency | 0.175 of the player's momentum, before the game's mass and layer factor | [dynamic bodies](dynamic-bodies.md#the-players-shove) |
| Contact warm start | A contact within 2 units of last substep's starts with 90% of its impulse; passes alternate direction | [dynamic contacts](dynamic-narrowphase.md#warm-starting) |
| Swim settle | A rising swimmer stops at the 10-unit rest depth; above it, gravity pulls the float point back down | [walk mode](walk-mode.md#gaits-jump-and-swim) |
| Swim breadcrumb trail | A point every 128 units, the last 64 kept; joined within 1,024 units, serves targets within 512 of its end | [navigation](navigation.md#swimming-after-the-player) |
| Already-known tome notice | `sAlreadyKnown`, a space, the spell name, and a full stop | [spellcasting](spellcasting.md#reading-a-tome) |
| Alchemy craft button | Shown with two or more chosen ingredients, whether or not they share an effect | [crafting](crafting.md#buttons-and-questions) |
| Load door name | Interior: the far cell's `FULL`; exterior: the worldspace's `FULL`, never the cell's | [interaction](doors.md#load-doors) |
| Menu controller count | One controller, GFx's default, whatever is connected | [AS2 input](as2-input.md#who-sets-the-focus) |
| Tween camera turn direction | Skills turns the view up, Magic left, Items right, and Map down, as the entries sit | [Tween menu](tween-menu.md#camera) |
| Installed Content list | Always the seven-entry `HMCC` list, never the Anniversary Edition `HMAE` one | [system menu](system-menu.md#help-and-installed-content) |
| Spell card effect lines | Each shown effect's description, joined with one space | [magic](magic.md#magic-menu) |
| Spell card numbers | A whole number shows no decimals; any other shows up to two | [magic](magic.md#magic-menu) |
| Spell card `castTime` | 1 for a spell that is not concentration; the movie only tests for 0 | [magic](magic.md#magic-menu) |
| Loading screen image space | A loading screen draws through `LSIS`, as the main menu does; the name says so, but only the main menu was read. The world's modifiers and screen fade are left out | [loading screens](loading-screens.md#image-space) |
| Favourite tie | Two forms used as often: the one used last wins; the game leaves the order open | [general stats](statistics.md#how-opensky-counts) |
| Favourite weapon uses | Each melee swing and bow or crossbow shot; staves and scrolls do not count | [general stats](statistics.md#how-opensky-counts) |
| Shouts Learned | A taught word counts for a shout the player could not use before; the game's "adds a shout" check is read that way | [general stats](statistics.md#how-opensky-counts) |
| Conversation scene meeting | A pair may walk together for 30 s; after that its scene waits 60 s before it tries again; a meeting no scene asks for in 2 s ends | [scenes](conversation-scenes.md) |
| Scene line facing wait | A line waits at most 3 s for its speaker to turn to the listener | [scenes](conversation-scenes.md) |
| Dodge limit | A fighter dodges at any threat score above 0; the game's limit is not known | [danger avoidance](danger-avoidance.md#in-opensky) |
| Dodge move speed | 370 units a second times the move of a sidestep for every actor | [danger avoidance](danger-avoidance.md#in-opensky) |
| Avoid Threat Chance default | 0.2 for a combat style that leaves the value out | [danger avoidance](danger-avoidance.md#in-opensky) |
| Auto-aim window axis | The window is measured against the screen height on both axes | [combat assist](combat-assist.md#in-opensky) |
| Aggro warning line | An actor that warns by its aggro radius says a line of the Trespass subtype | [combat behavior](aggro-radius.md) |
| NPC weapon draw time | An NPC takes 0.5 s to draw and 0.5 s to sheathe; the game times both by the clips. A graph that reports `IsEquipping` holds the draw at most 2 s longer | [condition functions](condition-functions-world.md#combat-actions) |
| Follower command busy wait | A follower that cannot start its walk is asked again for 10 s, then the order ends | [follower commands](follower-commands.md) |
| Melee magnetism signs and look scale | Both terms turn toward the target; the look input is the frame's view turn, scaled by a turn speed of 2π rad/s; an object counts within 192 units | [combat assist](combat-assist.md#in-opensky) |
| Alarm flee distance | An NPC criminal that a guard answers runs 2000 units straight away from the guard, along the ground | [crime reports](crime-reports.md#where-opensky-differs) |
| Bribe cost text | `<BribeCost>` shows the bribe amount rounded down to whole gold, as `Actor.GetBribeAmount` returns an integer | [dialogue menu](dialogue-menu.md#text) |
| Dialogue edge look speed unit | `fPCDialogueLookSpeed` 10 is read as 10 pointer points of look input per 1/60 s | [dialogue camera](dialogue-camera.md) |
| When an explosion points almost straight down | Its unit direction has a z below -0.95 | [explosions](explosions.md#damage) |
| Explosion line of sight width | A sphere of radius 1 swept from the start to the actor | [explosions](explosions.md#damage) |
| Stage debris force | A destruction stage throws its debris with a force of 100 | [destruction](papyrus-destruction.md#in-the-game) |
| Ignore External Damage hold | Damage that is not forced leaves the health 0.001 percent above the flagged stage | [destruction](papyrus-destruction.md#in-the-game) |
| Wider kill cam target search | With no aim help target, an actor counts when the aim line passes within its capsule radius plus 32 units | [kill cam](kill-cam.md#bow-and-spell-kill-cams-in-the-game) |
| Physics impact reach on objects | A fast body checks the destructible objects whose origin is within its bounding radius plus 128 units | [destruction](papyrus-destruction.md#where-opensky-differs) |
| Placed explosion object rotation | Pitch tips it along the flight's rise and the heading turns clockwise from north to the flight; there is no roll | [explosions](explosions.md#where-opensky-differs) |
| Placed explosion object owner | The crime owner of the explosion's source: the destroyed reference, or else the shooter | [explosions](explosions.md#where-opensky-differs) |
| Stage explosion offset | A uniform random direction, times a uniform random share of the bound radius | [destruction](papyrus-destruction.md#in-the-game) |
| Spell kill cam damage | The release check sums the spell's harmful Health value modifiers, before resistance | [kill cam](kill-cam.md#bow-and-spell-kill-cams-in-the-game) |
| Damage stage node range | A `BSDamageStage` node shows from its minimum to its maximum stage, both included | [NIF](../formats/nif.md) |
| Enchanting slider opening | The magnitude slider opens when a weapon base is chosen while a weapon is chosen | [enchanting](enchanting.md#enchanting-menu) |
| Enchanting slider base | With two bases, the slider's maximum comes from the first base's first effect | [enchanting](enchanting.md#the-magnitude-slider-in-the-game) |
| Made apparel cost | A made apparel enchantment stores the weapon cost formula at the soul's share of the maximum, for its value | [enchanting](enchanting.md#the-magnitude-slider-in-the-game) |
| Enchanting spell cost tab | `Mod Spell Cost` on an enchantment base binds the base to the spell tab | [enchanting](enchanting.md#the-magnitude-slider-in-the-game) |
| Made value and temper | A tempered copy's value multiplier applies after a made enchantment's worth is added | [enchanting](enchanting.md#the-magnitude-slider-in-the-game) |
| Vendor stock order | A buy takes the chest's copies before the vendor's own, and a sale pays from the chest's gold first | [vendor factions](vendor-factions.md#stock-gold-and-what-a-vendor-takes-in-the-game) |
| Vendor's worn items | The vendor's own side leaves out the items it wears | [vendor factions](vendor-factions.md#stock-gold-and-what-a-vendor-takes-in-the-game) |
| Copy row stolen count | A row per copy counts the stolen copies from the plainest row up | [item copies](item-copies.md#names-and-poisons-in-the-game) |
| Weapon attack loop end | The `WEAP` `NAM7` loop stops on the `attackStop` animation event | [item records](../formats/item-records.md) |
| Attack set choice | The attack travel reads the first animation set whose hand type ranges hold and that lists attacks | [attack data](attack-data.md) |
| Towing horse and actors | A horse that tows a cart meets other actors as solid upright capsules from 64 units below to 256 above its feet, and does not steer round them | [opening cart ride](opening-cart-ride.md#tullius-at-the-gate) |
| Body radii timing | The range gate adds both radii at every combat step, not only after the first equipment choice | [attack data](attack-data.md) |
| Stalled NPC shot | A shot whose graph has not loosed it 20 s after its draw started is dropped, so the archer can attack again | [archery](archery.md#npc-archers) |
| Cone ripple strength | A cone's water ripple of size s is a ring of strength s ÷ 100, at most 1 | [spell delivery](spell-delivery.md) |
| Rune aim direction | A rune is aimed along the camera's direction from the casting hand, not the character's heading and pitch | [spell delivery](spell-delivery.md) |
| Placed hazard first test | A placed hazard tests the actors inside as soon as it is placed, then once per target interval | [traps](traps.md#hazards) |
| Placed hazard caster | The `HAZD` record stands in for the temporary caster of a placed hazard's spell | [traps](traps.md#hazards) |
| Hazard ground ray | Flag `0x10` drops a hazard along a ray from 32 units above it down to 4096 units | [traps](traps.md#hazards) |
| Debris ground reach | A physics debris piece falls to the ground within 4096 units below its spawn point, and stays there | [explosions](../formats/explosions.md#runtime) |
| Kill cam actor middle | An actor's middle, for a shot's target percent, is half its capsule height above its feet | [kill cam](kill-cam.md#playing-a-shot) |
| Kill cam near target point | The near target distance is measured to the target's chest, not to a chosen body part | [kill cam](kill-cam.md#playing-a-shot) |
| Kill cam early end | A shot that ends early, at its aim point or near the target, still plays its min time | [kill cam](kill-cam.md#playing-a-shot) |
| Face-caster art roll | The art's +X is world +Y crossed with its +Z (world +X when +Z runs along Y) | [art objects](../formats/art-objects.md) |
| Screen-space reflection details | The history weight is scaled by 0.8, the intensity; the specular strength is the largest channel of the specular colour; the edge fade is taken per axis, `(1 - x²)(1 - y²)`; the ray uses the normal rebuilt from the depth | [post effects](../rendering/post-effects.md#screen-space-reflections) |
| Sun visibility above its target | When the sun's visibility is above a new, lower target, it falls toward it at the same 4 per second it rises | [celestial sky](celestial-sky.md#sizes) |
| NPC door point | A walker uses a load door from the arrival marker in front of it, which the far door's `XTEL` names, not from the door reference, which often stands in a wall | [NPC door travel](npc-door-travel.md#in-opensky) |
| Velocity-obstacle details | An obstacle's radius is its capsule radius, at least 16; equal movers give way by object ID; the edge horizon is 1 s; the goal circle is 12 units; an open edge counts within 128 units of height | [navigation](navigation.md#blocked-walks) |
| `EFSH` flags word missing | A `DATA` too short to hold the flags word reads it as 0 before the legacy rule | [effect shaders](../formats/effect-shaders.md#data) |
| Script unequip of a locked item | `UnequipItem` from a script takes off an item equipped with prevent removal, and clears the lock | [armour](../formats/armor.md#equip-rule) |
| Newly active master's place | A master that joins only because another plugin needs it, and is not a master file, goes at the end of the list | [load order](../formats/plugins-txt.md#plugin-masters) |
| Backward navmesh search | The search back from the goal uses the same links in reverse, and a door becomes its far door | [navmesh](../formats/navmesh.md#how-the-game-uses-an-entry) |
| Held weapon membrane | A weapon enchantment shader covers every held weapon model of the actor, not only the enchanted one | [effect shaders](../formats/effect-shaders.md#weapon-enchantment-target) |
| Missing water multiplier | A weather of form version 36 or above without `NAM0` component 14 multiplies the water by white; a `VTXT` grass share becomes a byte by truncating `share x 255` | [weather records](../formats/weather.md#nam0-colors), [grass](grass.md#texture-shares) |
