import Foundation
import OpenSkyActorsInterface
import OpenSkyCamera
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenus
public import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `MapTravelContextAdapter` reads from the session.
@MainActor
public protocol MapTravelContextHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var combat: any CombatPort { get }
    var crime: any CrimePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var inventory: any InventoryPort { get }
    var magic: any MagicPort { get }
    var streamer: any CellStreamerPort { get }
}

/// What `MapTravelAdapter` reads from the session.
@MainActor
public protocol MapTravelHost: AnyObject, SendableMetatype {
    var furniture: any FurniturePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var loadingWorld: any LoadingScreenWorldPort { get }
    var mountWorld: any MountWorldPort { get }
    var packages: any PackagePort { get }
    var renderer: (any RendererPort)? { get }
    var saveGames: any SaveGameWorldPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// What may forbid a fast travel now. Part of `MapWorldAdapter`, over its own narrow host.
public struct MapTravelContextAdapter {
    public let game: any MapTravelContextHost
    public let mapRecords: MapRecordsAdapter
}

/// Part of `MapWorldAdapter`, over its own narrow host.
public struct MapTravelAdapter {
    public let game: any MapTravelHost
    public let mapRecords: MapRecordsAdapter
}

extension MapTravelContextAdapter {
    public var fastTravelContext: FastTravelContext {
        var context = FastTravelContext()
        let combat = game.combat.combatLoopSnapshot
        context.hostilesNear = combat.hostileCount > 0
        context.inAir = !(game.gameSession?.walkController.isGrounded ?? true)
        context.alarmed = game.crime.isPlayerPursued
        context.takingHealthDamage = game.magic.magicMenu.isPlayerTakingHealthDamage
        let streamer = game.streamer
        context.locationForbidsFastTravel = streamer.currentCellLocation
            .flatMap { streamer.residentScene(at: $0)?.forbidsFastTravel } ?? false
        context.destinationInOtherWorldspace = streamer.interiorScene != nil
            || mapRecords.mapWorldspace.map { $0.editorID != streamer.worldspaceEditorID } == true
        if game.inventory.runtime != nil {
            context.overencumbered = FastTravelRule.isOverencumbered(
                carried: game.inventory.armourWeights.playerCarriedWeight,
                capacity: game.actorValues.runtime?.value(
                    at: ActorValueIdentity.carryWeightIndex, on: .player
                )
            )
        }
        return context
    }
}

extension MapTravelAdapter {
    /// The trip takes game time for the walk, then lands at the marker.
    public func travel(to marker: MapMarkerSite, isFromMap: Bool) -> Bool {
        let streamer = game.streamer
        guard
            let renderer = game.renderer, let gameSession = game.gameSession else { return false }
        game.furniture.stand(.player, exit: .instant)
        let from = gameSession.walkController.feetPosition
        let walk = game.mountWorld.flyingMounts.isEmpty ? mapRecords.game.menuRecords?
            .movementConfiguration.travelSpeed.value ?? PlayerMovementConfiguration
            .fallbackTravelSpeed : FastTravelRule.dragonSpeed
        let seconds = FastTravelRule.gameSeconds(
            distance: simd_distance(from, marker.position), walkSpeed: walk,
            speedMultiplier: mapRecords.mapSettings.fastTravelSpeedMultiplier,
            timeScale: gameSession.currentTimescale
        )
        gameSession.gameTime.skipTime(
            to: GameClock(totalGameSeconds: gameSession.gameClock.totalGameSeconds + seconds)
        )
        let timescale = Double(max(gameSession.currentTimescale, 1))
        game.packages.passTravel(seconds: Float(seconds / timescale))
        // The game shows a loading screen for every fast travel.
        game.loadingWorld.coverMove(to: marker.position)
        let arrival = mapRecords.mapWorldspace?.clampedToFixedArea(marker.position)
            ?? marker.position
        game.mountWorld.takeMountsAlong(on: MountTrip(
            position: arrival,
            heading: CombatActorObservation.heading(fromYaw: gameSession.freeFlyCamera.yaw),
            worldspace: mapRecords.mapWorldspace?.editorID ?? streamer.worldspaceEditorID,
            isFromMap: isFromMap
        ))
        let camera = SceneCamera.teleport(to: arrival, yaw: gameSession.freeFlyCamera.yaw)
        // The markers belong to the map's worldspace, which can be the current one's parent.
        if let world = mapRecords.mapWorldspace?.editorID, world != streamer.worldspaceEditorID {
            streamer.enterWorldspace(world, camera: camera)
        } else if streamer.interiorScene != nil {
            streamer.leaveInterior(camera: camera)
        } else {
            renderer.camera = camera
            gameSession.reseedMovement(camera: camera)
        }
        game.scripts.runtime?
            .queuePlayerFastTravelEnd(gameHours: Float(seconds / GameClock.secondsPerHour))
        game.saveGames.autosave(.travel)
        return true
    }
}
