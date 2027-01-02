// The second stage of a session: every adapter and coordinator over the streamer and the
// frame session. Each adapter registers its frame steps and session events as it is
// built, and the phase enums order them (docs/opensky/decisions/session-scope.md).

import Foundation
import OpenSkyActorAdapters
import OpenSkyActorPresentation
import OpenSkyAgentAdapters
import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombat
import OpenSkyCombatAdapters
import OpenSkyConditions
import OpenSkyEffects
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryAdapters
import OpenSkyInventoryInterface
import OpenSkyMagic
import OpenSkyMagicAdapters
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyPerception
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyProgression
import OpenSkyProgressionAdapters
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkySessionAdapters
import OpenSkySessionInterface
import OpenSkyStoryAdapters
import OpenSkyTerrain
import OpenSkyWeather
import OpenSkyWorld
import OpenSkyWorldInterface
import simd

/// Builds the second stage of a session over its scope.
struct GameSessionScopeBuild {
    unowned let scope: GameSessionScope

    /// The first stage of a session: the streamer over the loaded world. The session scope
    /// is built over it, so every adapter reads a streamer that exists.
    static func makeStreamer(session: CellSession, renderer: Renderer, radius: Int32)
        -> CellStreamer
    {
        // A swap keeps the poses of the fallen, and those of the last session are not ours.
        renderer.scene.ragdollPoses = [:]
        renderer.scene.severedHeadPoses = [:]
        return CellStreamer(
            center: CellCoordinate(x: FirstRenderCell.gridX, y: FirstRenderCell.gridY),
            radius: radius,
            runner: session.runner,
            sink: { [weak renderer] scene, camera in
                do {
                    if let shown = renderer?.scene {
                        scene.continueActors(of: shown)
                    }
                    try renderer?.setScene(scene, camera: camera)
                } catch {
                    logger.error(
                        "[ERROR] scene swap failed: \(String(describing: error), privacy: .public)"
                    )
                }
            }
        )
    }

    /// Builds every session member over `stage`. A member the frame reads is built here, so
    /// it registers before the first frame.
    func build(over stage: SessionStage) {
        let gameSession = stage.gameSession
        let streamer = stage.streamer
        let provider = stage.data
        scope.streamer.placedRecords = provider.placedRecords
        scope.streamer.navmeshRoutes = provider.navmeshRoutes
        linkSessionQueries(gameSession: gameSession)
        scope.streamer.doorState.doors = DoorSettings.resolve(store: provider.gameSettings)
        if let cellRunner = scope.cellRunner {
            gameSession.renderer.attachTextureStreaming(to: cellRunner)
        }
        scope.runtimeState.reloadGlobals()
        scope.streamer.runtimeStates.bind(to: scope.worldState)
        registerAssetDrains(gameSession: gameSession)
        registerFrame(gameSession: gameSession)
        registerWorldQueries(gameSession: gameSession, streamer: streamer)
        registerMenus(gameSession: gameSession)
        GameSessionScopeCellReset.build(
            scope: scope, provider: provider, gameSession: gameSession, streamer: streamer
        )
        gameSession.audio.animationEvents = AnimationEventCoordinator(world: scope.animationEvents)
        buildAdapters()
    }

    /// Each adapter registers as it is built.
    private func buildAdapters() {
        _ = scope.aiWorld
        _ = scope.audioWorld
        _ = scope.scriptWorld
        _ = scope.messageWorld
        _ = scope.inventoryWorld
        _ = scope.lockWorld
        _ = scope.perkActivationWorld
        _ = scope.playerWorld
        _ = scope.actorWorld
        _ = scope.magicWorld
        _ = scope.hazardWorld
        _ = scope.effectsWorld
        _ = scope.trapControl
        _ = scope.combatWorld
        _ = scope.ragdollWorld
        _ = scope.idleWorld
        _ = scope.actorGraphWorld
        _ = scope.vehicleWorld
        _ = scope.mountWorld
        _ = scope.beastForms
        _ = scope.activationRefusals
        _ = scope.dragonFlightWorld
        _ = scope.objectAnimationWorld
        _ = scope.effectGraphWorld
        _ = scope.clothWorld
        _ = scope.actorCameraBodies
        _ = scope.playerGrab
        _ = scope.animationEvents
        _ = scope.dialogueWorld
        _ = scope.storyWorld
        _ = scope.followerCommandWorld
        _ = scope.cinematicWorld
        _ = scope.loadingWorld
        _ = scope.benchmarkWorld
    }

    /// Off-main loads enter before the world tick, and the coordinators that wait on them
    /// go right after.
    private func registerAssetDrains(gameSession: GameSession) {
        let assetDrains = gameSession.assetDrains
        assetDrains.register(.scripts) { [weak scope] _ in scope?.scripts.drainLoads() }
        assetDrains.register(.audio) { [weak scope] _ in scope?.audio.drainLoads() }
        // Menu movies decode off the main actor, so a menu opens without a stall.
        let movies = scope.swfMovies
        movies.prefetch(SWFMovieSource.menuMoviePaths)
        assetDrains.register(.menuMovies) { _ in movies.drain() }
        // One clip loader for idles, gaits, and combat reactions.
        guard let clips = scope.animationClips else { return }
        assetDrains.register(.animationClips) { [weak scope] _ in
            clips.drain()
            scope?.idles.drainLoads()
            scope?.npcAnimation.applyArrivedClips()
        }
    }

    /// What the player's animations hang on its body, and on the arms in first person.
    private func connectPlayerProps(gameSession: GameSession) {
        scope.streamer.events.onPlayerPropsChanged = { [weak gameSession] held in
            gameSession?.rigSteps.setPlayerProps(held)
        }
        scope.streamer.events.isFirstPersonView = { [weak gameSession] in
            gameSession?.movementMode == .walk
        }
    }

    private func registerFrame(gameSession: GameSession) {
        scope.streamer.profiler = gameSession.renderer.profiler
        // Published inside the frame's own update, so the poses the pass uploads
        // are the ones this frame simulated.
        scope.streamer.events.onDynamicPosesChanged = { [weak gameSession] deltas in
            gameSession?.instancePoses.dynamicDeltas = deltas
        }
        connectPlayerProps(gameSession: gameSession)
        connectLoadDoors()
        scope.streamer.events.onRandomDoorLeadsNowhere = { [weak scope] in
            _ = scope?.messages.postWorldNotice(.randomDoorLeadsNowhere)
            scope?.activationRefusals.playFailedSound()
        }
        let input = scope.cameraInput
        gameSession.frameSteps.register(.streaming) { [weak scope, weak gameSession] _ in
            guard scope != nil, let gameSession else { return }
            stepStreaming(gameSession: gameSession, input: input)
        }
        // The center cell's regions feed region-weighted weather selection, on
        // the draw loop's thread.
        scope.streamer.events.onCenterRegionsChanged = { [weak gameSession] regions in
            gameSession?.weather?.setRegions(regions)
        }
        scope.streamer.events.onInteractionTargetChanged = { [weak scope] target in
            guard let scope else { return }
            scope.hud.updateTarget(scope.inventoryWorld.perks.labelled(target))
            let item = target.flatMap { $0.interaction.action == .take ? $0.interaction.base : nil }
            let value = item == nil ? nil
                : target.flatMap { scope.inventory.runtime?.value(of: $0.interaction) }
            scope.hud.updateTargetItem(item.flatMap { item in
                scope.inventory.itemCards.itemCard(for: item).map { card in
                    HUDTargetItem(
                        weight: card.weight,
                        value: value ?? card.value,
                        stat: HUDItemStat.of(
                            card, item: item,
                            stats: scope.combat.shownGearStats, texts: scope.mapWorld.settingTexts()
                        )
                    )
                }
            })
        }
        registerPlayTimeSteps(gameSession: gameSession)
        // After streaming, so the HUD reads the streamer's update of this frame.
        gameSession.frameSteps.register(.hud) { [weak scope, weak gameSession] _ in
            guard let scope, let gameSession else { return }
            // Before the HUD draws, so a skill notice from this frame shows now.
            scope.progressionWorld.training.run(scope.progression.takeCommands())
            scope.updateQuestNotices()
            scope.hud.updatePlayerModes(hudModeInputs(gameSession))
            scope.hud.updateSneakEye(scope.perception.runtime?.sneakEye.shown)
            scope.hud.updateAlert(scope.magic.castsAtBadPlace)
            scope.hud.setActivateLocked(scope.playerControlLocks.disabled.contains(.activate))
            if
                let crosshair = scope.followerCommandWorld.crosshair(
                    for: scope.inventoryWorld.perks.labelled(scope.streamer.interactionTarget),
                    texts: scope.mapWorld.settingTexts()
                )
            {
                scope.hud.updateTarget(crosshair.target)
                scope.hud.setIdlePrompt(crosshair.prompt)
            }
            scope.hud.updateCompass(scope.compass.frame(of: scope.hud.questTargets))
            scope.hud.updateFrame()
        }
    }

    /// Settings, key bindings, menu text, sounds, and the frame tick that every menu movie
    /// shares. Menu mode drives the renderer's world-sim pause and clears held world input
    /// on entry, so no key sticks while the menu owns input.
    private func registerMenus(gameSession: GameSession) {
        let renderer = gameSession.renderer
        scope.playerSettings.loadControlMap(attempt { try scope.controlMapLoader?() })
        scope.playerSettings.applyAll()
        scope.audio.engineStarted
            .register(.playerSettings) { [weak scope] _ in scope?.playerSettings.applyAll() }
        if let labels = scope.menuTextLoader?() {
            renderer.swfTextTranslator = { labels.label(for: $0) }
        }
        let router = scope.menuRouter
        wireGamepad(router.monitor)
        let sounds = MenuSoundPlayer(MenuSoundDependencies(game: scope.ports))
        renderer.swfSoundPlayer = { sounds.play(editorID: $0 ?? MenuSoundPlayer.okSound) }
        let ticks = router.ticks
        let monitor = router.monitor
        gameSession.frameSteps.register(.menuRouting) { [ticks, weak renderer, monitor] _ in
            ticks.tick(renderer: renderer, monitor: monitor)
        }
        let menus = scope.menuMode
        let blur = scope.effects
        gameSession.frameSteps.register(.menuBlur) { [weak gameSession, weak menus, weak blur] _ in
            guard let gameSession, let menus, let blur else { return }
            blur.setMenuBlur(
                MenuBlur.wanted(open: menus.stack.identifiers), on: &gameSession.imageSpace
            )
        }
        let input = scope.cameraInput
        scope.menuMode.onModeChange = { [weak scope, weak gameSession, weak input] route, paused in
            gameSession?.worldSimPaused = paused
            if let scope {
                scope.screen
                    .setMenuCursorFree(scope.menuRouter.menuCursorFree(for: route))
            }
            // Released on the route flip, not the pause: the dialogue menu
            // captures input without stopping the world.
            if route == .menu {
                input?.releaseAll()
            }
        }
    }

    /// The player states the HUD movie has a mode for.
    private func hudModeInputs(_ gameSession: GameSession) -> HUDModeInputs {
        HUDModeInputs(
            movementDisabled: scope.scripts.bridge?.stateLinks.isPlayerMovementEnabled == false,
            sneaking: scope.player.isSneaking,
            swimming: gameSession.walkController.isSwimming,
            ridingHorse: scope.mounts.drive?.kind == .horse,
            weaponDrawn: scope.combat.isWeaponDrawn,
            favor: scope.followerCommands.isChoosing,
            menus: scope.menuMode.stack.identifiers.filter {
                $0 != LockpickingMenuController.identifier || scope.lockpickingMenu.movie.isLoaded
            },
            worldPaused: scope.menuMode.isWorldSimPaused
        )
    }

    private static func interactionRay(
        of gameSession: GameSession, reach: InteractionReach
    ) -> InteractionRay? {
        PlayerViewRay.make(
            mode: gameSession.movementMode,
            camera: gameSession.freeFlyCamera,
            pivot: gameSession.rigs.thirdPersonPivot(
                feet: gameSession.walkController.drawnFeetPosition
            ),
            framing: gameSession.motion.thirdPersonOffset,
            reach: reach
        )
    }

    /// The feet position comes from the walk controller, because the streamer
    /// receives only the eye position.
    private static func playerCapsule(of gameSession: GameSession) -> PlayerCapsuleState? {
        guard gameSession.movementMode.isPlayerControlled else { return nil }
        return PlayerCapsuleState(
            capsule: gameSession.walkController.capsule,
            feetPosition: gameSession.walkController.feetPosition,
            plannedVelocity: gameSession.walkController.plannedVelocity
        )
    }

    private static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "CellStream"
    )
}

extension GameSessionScopeBuild {
    /// The door's own animation says when its fade starts.
    private func connectLoadDoors() {
        scope.streamer.events.onLoadDoorUsed = { [weak scope] door in
            scope?.objectAnimationWorld.openLoadDoor(door) ?? false
        }
        scope.streamer.events.isLoadDoorMoving = { [weak scope] door in
            scope?.objectAnimationWorld.isLoadDoorMoving(door) ?? false
        }
        scope.streamer.events.isLoadDoorOpen = { [weak scope] door in
            scope?.objectAnimationWorld.isLoadDoorOpen(door) ?? false
        }
        scope.streamer.events.doorOpenState = { [weak scope] door in
            scope?.objectAnimationWorld.openState(of: door)
        }
    }

    /// The ground, collision, water, and worldspace the session reads from the streamer.
    private func registerWorldQueries(gameSession: GameSession, streamer: CellStreamer) {
        gameSession.motion.terrainSampler = { [weak streamer] position in
            streamer?.collision.sampleTerrain(at: position)
        }
        gameSession.motion.landHeight = { [weak streamer] point in
            streamer?.collision.landHeight(at: point)
        }
        gameSession.motion.collisionQuery = { [weak streamer] bounds in
            streamer?.collision.characterCollisionCandidates(overlapping: bounds) ?? []
        }
        gameSession.motion.characterCarry = { [weak streamer, weak scope] capsule, feet in
            guard let scope, playerCollision(in: scope).controllerCollides else { return .zero }
            return streamer?.dynamicBodies
                .characterCarry(capsule: capsule, feetPosition: feet) ?? .zero
        }
        gameSession.locomotion.sampleWater = { [weak streamer] position in
            streamer?.collision.water(at: position)
        }
        scope.streamer.events.onWorldspaceChanged
            .register(.weather) { [weak gameSession] editorID in
                gameSession?.weather?.setWorldspace(editorID: editorID)
                if let gameSession {
                    Self.holdAtBorders(of: editorID, in: gameSession)
                }
            }
        gameSession.motion.onBorderReached = { [weak scope] in
            guard let scope else { return }
            let texts = scope.mapWorld.settingTexts(WorldRefusalText.self)
            _ = scope.messages.postNotification(texts[.leavingBorderRegion])
        }
    }
}

extension GameSessionScopeBuild {
    /// The gamepad plays through the same dispatcher and bindings as the keys, and the
    /// Controls page can wait for one of its buttons.
    private func wireGamepad(_ monitor: GamepadMonitor) {
        let store = scope.playerSettings.store
        monitor.isEnabled = { store.bool(.gamepadEnabled) }
        monitor.cameraInput = scope.cameraInput
        monitor.bindings = { [weak scope] in scope?.playerSettings.bindings ?? InputBindings() }
        monitor.applyEdge = { [weak scope] edge in
            guard let scope else { return }
            if edge.phase == .press, let name = edge.action.helpEvent {
                scope.messages.noteInputEvent(name)
            }
            scope.dispatcher.apply(edge.action, edge.phase)
        }
        monitor.onCapturedButton = { [weak scope] code in
            scope?.systemMenu.captureGamepad(code: code) ?? false
        }
        monitor.onMenuZoom = { [weak scope] pull in
            scope?.mapMenu.zoom(steps: pull, gamepad: true)
        }
        monitor.onMenuItemZoom = { [weak scope] in
            scope?.inventoryMenu.switchZoom()
            scope?.containerMenu.switchZoom()
            scope?.menuScreens.switchItemZoom()
        }
        monitor.onMenuLookAxis = { [weak scope] stick in
            scope?.raceMenu.lookStick(stick)
            scope?.inventoryMenu.lookStick(stick)
            scope?.containerMenu.lookStick(stick)
            scope?.menuScreens.lookStick(stick)
            scope?.mapMenu.steer(stick)
        }
        monitor.onMenuCursorAxis = { [weak scope] stick, aspectRatio in
            guard let map = scope?.mapMenu else { return false }
            if let place = map.steeredCursor {
                scope?.screen.placeCursor(place)
            }
            return map.pushCursor(stick, aspectRatio: aspectRatio)
        }
    }
}

extension GameSessionScopeBuild {
    /// The worldspace's border regions hold the player inside them. A new worldspace has no
    /// last good place yet.
    private static func holdAtBorders(of editorID: String, in gameSession: GameSession) {
        guard let store = gameSession.weather?.store else { return }
        let outlines: [[SIMD2<Float>]] = store.worldspaceByEditorID[editorID]
            .map { store.borderOutlines(worldspace: $0) } ?? []
        gameSession.motion.border = outlines.isEmpty ? nil : BorderHold(outlines: outlines)
    }
}

extension GameSessionScopeBuild {
    func linkSessionQueries(gameSession: GameSession) {
        gameSession.loadedGridRadius = scope.streamer.grid.radius
        // `SetVehicle` linked the player; a horse or a seat does not count.
        gameSession.playerHasVehicleLink = { [unowned scope] in
            scope.vehicles.core.boardedRiders.contains(.player)
        }
        gameSession.menuAnimatesPlayer = { [unowned scope] in scope.raceMenu.isOpen }
    }

    /// A rider's use key dismounts, and in command mode it picks the follower's target,
    /// instead of activating the world; a held press on a loose object grabs it. The cells
    /// follow the player's own view, never a map or cinematic camera.
    func stepStreaming(gameSession: GameSession, input: CameraInputState) {
        let pressed = input.consumeActivation()
        // Each handler takes a key-down; on a frame without one, a follower under the
        // crosshair would read as a new press and a rider would dismount.
        let takesPress = pressed && (
            scope.mountWorld.takeActivation()
                || scope.followerCommandWorld.takeActivation()
                || scope.playerGrab.takeActivation()
        )
        let activate = pressed && !takesPress
        scope.followerCommandWorld.advanceUseKey(
            by: gameSession.lastCameraDelta, isDown: input.isActivationHeld
        )
        scope.playerGrab.advanceUseKey(
            by: gameSession.lastCameraDelta, isDown: input.isActivationHeld
        )
        let locks = scope.playerControlLocks.disabled
        scope.streamer.doorState.automaticDoorsLocked = !AutomaticDoorCrossing.allowsPlayer(
            activateLocked: locks.contains(.activate), fightingLocked: locks.contains(.fighting)
        )
        scope.streamer.doorState.riderFeet = scope.mounts.isActive
            ? gameSession.walkController.feetPosition : nil
        scope.streamer.isFreeFly = gameSession.movementMode == .fly
        scope.streamer.update(
            cameraPosition: gameSession.dialogueCameraSteps.playerViewPosition,
            // While activation is disabled the game runs no pick and clears the target
            // (docs/skyrim/world/activation-pick.md#when-the-pick-runs).
            interactionRay: scope.playerControlLocks.disabled.contains(.activate) ? nil
                : Self.interactionRay(of: gameSession, reach: scope.followerCommandWorld.pickReach),
            activate: activate,
            playerCapsule: playerCollision(in: scope).controllerCollides
                ? Self.playerCapsule(of: gameSession) : nil,
            frameTime: gameSession.lastCameraDelta,
            transitionTime: gameSession.lastTransitionDelta
        )
        let walk = gameSession.walkController
        scope.streamer.actors.recordPlayerSwim(at: walk.feetPosition, isSwimming: walk.isSwimming)
        gameSession.sky.skyStaticReferences = scope.streamer.skyStaticReferences
        gameSession.complexScene.startFrame(objects: scope.streamer.complexSceneObjects)
    }
}

/// What the player's body and controller collide as: changed while it sits or rides.
/// A seated or riding player's controller collides with nothing.
@MainActor
private func playerCollision(in scope: GameSessionScope) -> ActorCollisionState {
    scope.idles.seatedCollision.state(
        of: .player, vehicle: scope.vehicles.core.links[.player]?.carrier
    )
}

extension GameSessionScopeBuild {
    /// The steps that count time the player spends in the unpaused game.
    private func registerPlayTimeSteps(gameSession: GameSession) {
        gameSession.worldTick.register(.survivalMode) { [weak scope] _ in
            scope?.survivalMode.tick()
        }
        gameSession.worldTick.register(.miscStats) { [weak scope] deltaTime in
            scope?.miscStatsDays.tick()
            scope?.progression.advanceLevelNotice(by: deltaTime)
        }
    }
}
