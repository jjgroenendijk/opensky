// App side of `RagdollCoordinator`: steps it from the renderer's frame hooks and
// answers `RagdollSessionWorld` from the streamer, the render scene, and the
// other session systems. The rules live in the coordinator
// (docs/opensky/core/coordinators.md).

import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyCells
public import OpenSkyCombat
public import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyEffects
import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `RagdollWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol RagdollWorldHost: AnyObject, SendableMetatype {
    var audioFileSystem: (any GameFileSource)? { get }
    var cinematicWorld: any CinematicCameraWorldPort { get }
    var crime: any CrimePort { get }
    var ragdoll: any RagdollPort { get }
    var renderer: (any RendererPort)? { get }
    var gameSession: (any GameSessionPort)? { get }
    var streamer: any CellStreamerPort { get }
    var combatRecords: (any CombatRecordsPort)? { get }
    var idleWorld: any IdleWorldPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var vehicleWorld: any VehicleWorldPort { get }
    var mountWorld: any MountWorldPort { get }
}

/// Answers `RagdollSessionWorld` from the session systems `game` owns.
/// Every host a `RagdollWorldAdapter` part reads, all one object.
public typealias RagdollWorldHosts = HeldDeathsHost & KillCountHost & RagdollDeathsHost &
    RagdollPlayerFallHost & RagdollPoseReadsHost & RagdollRecoveryHost & RagdollRemainsHost &
    RagdollWorldHost

public final class RagdollWorldAdapter {
    public let game: any RagdollWorldHost

    let hosts: any RagdollWorldHosts
    private let cameraSides = DownedCameraSides()

    public var recovery: RagdollRecoveryAdapter {
        RagdollRecoveryAdapter(
            game: hosts, poseReads: poseReads, heldDeaths: HeldDeathsAdapter(game: hosts)
        )
    }

    public var remains: RagdollRemainsAdapter {
        RagdollRemainsAdapter(game: hosts, poseReads: poseReads)
    }

    var playerFall: RagdollPlayerFallAdapter {
        RagdollPlayerFallAdapter(game: hosts, recovery: recovery, cameraSides: cameraSides)
    }

    public var poseReads: RagdollPoseReadsAdapter {
        RagdollPoseReadsAdapter(game: hosts)
    }

    public var deaths: RagdollDeathsAdapter {
        RagdollDeathsAdapter(
            game: hosts, poseReads: poseReads, kills: KillCountAdapter(game: hosts)
        )
    }

    public init(game: some RagdollWorldHosts) {
        hosts = game
        self.game = game
    }

    /// Nil without game data, so the runtime stays nil.
    public func sessionData() -> RagdollSessionData? {
        CommandRun(owner: self).sessionData()
    }

    public func run(_ commands: [RagdollCommand]) {
        CommandRun(owner: self).run(commands)
    }

    /// Carries out the ragdoll runtime's commands in the session.
    struct CommandRun {
        let owner: RagdollWorldAdapter

        func sessionData() -> RagdollSessionData? {
            let game = owner.game
            return game.combatRecords.map { provider in
                RagdollSessionData(
                    collisionModels: game.audioFileSystem.map(NIFCollisionLibrary.init),
                    materials: provider.materialTypes,
                    deathSettings: DeathSettings.resolve(store: provider.gameSettings)
                )
            }
        }

        func run(_ commands: [RagdollCommand]) {
            for command in commands {
                apply(command)
            }
        }

        private func apply(_ command: RagdollCommand) {
            let game = owner.game
            switch command {
            case let .actorDied(key):
                owner.recovery.endBleedoutByDeath(key)
                game.cinematicWorld.actorDied(key)
            case let .publishPoses(poses):
                game.renderer?.scene.ragdollPoses = poses
            case let .publishPlayerRagdoll(bones):
                game.gameSession?.playerAnimation?.setRagdollBones(bones)
            case let .publishSeveredHeads(poses):
                game.renderer?.scene.severedHeadPoses = poses
            case let .followBody(key, place):
                game.streamer.actors.followBody(
                    of: key, to: place.position, heading: place.heading, isAtRest: place.isAtRest
                )
            case let .stands(key):
                game.streamer.actors.raiseFallenActor(key)
            case .enterBleedout, .goDown, .leaveBleedout, .spareHealth, .enterKnockdown, .getUp,
                 .endKnockdown:
                recover(by: command)
            }
        }

        /// The commands of an actor that goes down and gets up again.
        private func recover(by command: RagdollCommand) {
            let recovery = owner.recovery
            switch command {
            case let .enterBleedout(key, isPlain): recovery.enterBleedout(key, isPlain: isPlain)
            case let .goDown(key): recovery.goDown(key)
            case let .leaveBleedout(key, fillsHealth):
                recovery.leaveBleedout(key, fillsHealth: fillsHealth)
            case let .spareHealth(key): recovery.spareHealth(of: key)
            case let .enterKnockdown(key): recovery.enterKnockdown(key)
            case let .getUp(key, feet, yaw): recovery.getUp(key, feet: feet, yaw: yaw)
            case let .endKnockdown(key): recovery.endKnockdown(key)
            default: break
            }
        }
    }
}

extension RagdollWorldAdapter: RagdollSessionWorld {}

extension RagdollWorldAdapter: RagdollWorldPort {}
