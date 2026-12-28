// `VehicleWorldAdapter` built over the started session: it registers its frame steps and
// session events as it is built (docs/opensky/decisions/session-scope.md).

import Foundation
import OpenSkyActorPresentation
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyTerrain
public import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension VehicleWorldAdapter {
    /// Without a stage, as in a test, it registers nothing.
    public convenience init(
        game: some VehicleWorldHost & VehicleSeatedLookHost & PlayerFeedingHost
            & RiderDismountHost,
        stage: SessionStage?
    ) {
        let reads = VehicleBodyReads(game: game)
        let feeding = PlayerFeeding(game: game) { feed, actor, target in
            reads.playIdle(editorID: feed.idleTree, on: actor, with: target)
        }
        self.init(game: game, riders: game, feeding: feeding)
        guard let stage else { return }
        let lookDown = MountSettings.resolve(store: stage.data.gameSettings).sittingMaximumLookDown
        let look = VehicleSeatedLook(game: game, lookDownLimit: lookDown)
        stage.gameSession.motion.seatedLookRules = { look.rules() }
        stage.gameSession.motion.isPlayerAIDriven = { [weak self] in
            self?.isPlayerAIDriven == true
        }
        registerVehicles(stage: stage)
    }

    private func registerVehicles(stage: SessionStage) {
        let gameSession = stage.gameSession
        if let wheels = WheelTick(owner: self).wheelLoader() {
            gameSession.assetDrains.register(.vehicleWheels) { _ in wheels.drain() }
        }
        gameSession.worldTick.register(.riderDismounts) { [weak self] delta in
            guard let self else { return }
            boardings.advance(by: delta)
            run(dismounts.advance(by: delta))
        }
        gameSession.worldTick.register(.vehicles) { [weak self, weak gameSession] delta in
            guard let self else { return }
            feeding.advance()
            run(vehicles.advance(dt: delta))
            // Only the end of a ride frees the seat; a chair holds the player too.
            let rides = vehicles.lastPoses[.player] != nil
            if ridesPlayer, !rides {
                gameSession?.motion.playerSeat = nil
            }
            ridesPlayer = rides
        }
    }
}

extension VehicleWorldAdapter {
    /// Loads the wheel contacts of vehicle meshes.
    struct WheelTick {
        let owner: VehicleWorldAdapter
    }
}

extension VehicleWorldAdapter.WheelTick {
    /// The loader of wheel contacts, or nil without the game files.
    func wheelLoader() -> AssetLoader<String, VehicleWheelSet>? {
        guard let files = owner.game.actorRecords?.scriptFileSystem else {
            return nil
        }
        let wheels = AssetLoader<String, VehicleWheelSet> { path in
            try VehicleWheels.wheelSet(in: NIFFile(data: files.contents(forPath: path)))
        }
        owner.wheelContacts.wheels = wheels
        return wheels
    }
}

/// What `VehicleSeatedLook` reads from the session. `GameViewController` conforms.
@MainActor
public protocol VehicleSeatedLookHost: AnyObject, SendableMetatype {
    var runtimeState: any RuntimeStatePort { get }
    var scripts: any ScriptPort { get }
    var vehicles: any VehiclePort { get }
}

/// A cart passenger's look rules; nil unless the player sits on a cart's fixed seat
/// (docs/skyrim/camera/vehicle-camera.md#looking-around-while-seated).
struct VehicleSeatedLook {
    /// The global that limits a cart passenger's look to either side, in radians.
    static let sittingAngleLimitGlobal = "SittingAngleLimit"

    let game: any VehicleSeatedLookHost
    let lookDownLimit: Float

    func rules() -> SeatedLookRules? {
        guard case .fixed? = game.vehicles.core.links[.player]?.seat else { return nil }
        let locks = game.scripts.bridge?.playerControlLocks ?? .none
        return SeatedLookRules(
            lookingEnabled: !locks.disabled.contains(.looking),
            sittingAngleLimit: game.runtimeState.globalResolution()
                .floatValue(editorID: Self.sittingAngleLimitGlobal) ?? 0,
            lookDownLimit: lookDownLimit
        )
    }
}
