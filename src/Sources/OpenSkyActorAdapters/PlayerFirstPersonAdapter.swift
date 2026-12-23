import OpenSkyActorPresentation
import OpenSkyActors
import OpenSkyActorsInterface
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPhysics
public import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `PlayerFirstPersonAdapter` reads from the session.
@MainActor
public protocol PlayerFirstPersonHost: AnyObject, SendableMetatype {
    var audio: any AudioPort { get }
    var gameSession: (any GameSessionPort)? { get }
    /// The app sees the session's concrete body and rig types.
    func setPlayerBody(_ body: PlayerBody) throws
    func setPlayerFirstPersonRig(_ rig: PlayerFirstPersonRig) throws
    var renderer: (any RendererPort)? { get }
}

/// Part of `PlayerWorldAdapter`, over its own narrow host.
public struct PlayerFirstPersonAdapter {
    public let game: any PlayerFirstPersonHost
    let state: PlayerPartState
}

extension PlayerFirstPersonAdapter {
    /// The footstep set follows the boots of the assembly just built.
    public func showPlayerBody(_ body: PlayerBody) throws {
        game.audio.updateFootstepSets(armatures: body.footstepArmatures)
        try game.setPlayerBody(body)
    }

    public func showFirstPersonRig(_ rig: PlayerFirstPersonRig) throws {
        try game.setPlayerFirstPersonRig(rig)
    }

    var playerFirstPersonRig: PlayerFirstPersonRig? {
        state.firstPersonRig()
    }

    var areFirstPersonArmsVisible: Bool {
        game.renderer?.areFirstPersonArmsVisible ?? false
    }

    var firstPersonFOVYRadians: Float? {
        game.gameSession?.firstPersonCamera.fovYRadians
    }

    public func setFirstPersonFOVY(radians: Float) {
        game.gameSession?.setFirstPersonFOVY(radians: radians)
    }

    var firstPersonArmsEnabled: Bool? {
        game.gameSession?.firstPersonArmsEnabled
    }

    public func setFirstPersonArmsEnabled(_ enabled: Bool) {
        game.gameSession?.firstPersonArmsEnabled = enabled
    }
}
