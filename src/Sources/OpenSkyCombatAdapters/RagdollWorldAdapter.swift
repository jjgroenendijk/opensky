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
public typealias RagdollWorldHosts = RagdollDeathsHost &
    RagdollPlayerFallHost & RagdollPoseReadsHost & RagdollRecoveryHost & RagdollRemainsHost &
    RagdollWorldHost

public final class RagdollWorldAdapter {
    public let game: any RagdollWorldHost

    let hosts: any RagdollWorldHosts

    public var recovery: RagdollRecoveryAdapter {
        RagdollRecoveryAdapter(game: hosts, poseReads: poseReads)
    }

    public var remains: RagdollRemainsAdapter {
        RagdollRemainsAdapter(game: hosts, poseReads: poseReads)
    }

    var playerFall: RagdollPlayerFallAdapter {
        RagdollPlayerFallAdapter(game: hosts, recovery: recovery)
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
                switch command {
                case let .reportMurder(key):
                    owner.recovery.endBleedoutByDeath(key)
                    game.crime.reportMurder(of: key, by: nil)
                    game.cinematicWorld.actorDied(key)
                case let .publishPoses(poses):
                    game.renderer?.scene.ragdollPoses = poses
                case let .publishPlayerRagdoll(bones):
                    game.gameSession?.playerAnimation?.setRagdollBones(bones)
                case let .publishSeveredHeads(poses):
                    game.renderer?.scene.severedHeadPoses = poses
                case let .enterBleedout(key):
                    owner.recovery.enterBleedout(key)
                case let .leaveBleedout(key):
                    owner.recovery.leaveBleedout(key)
                case let .enterKnockdown(key):
                    owner.recovery.enterKnockdown(key)
                case let .getUp(key, feet, yaw):
                    owner.recovery.getUp(key, feet: feet, yaw: yaw)
                case let .followBody(key, place):
                    game.streamer.actors.followBody(
                        of: key, to: place.position, heading: place.heading,
                        isAtRest: place.isAtRest
                    )
                case let .endKnockdown(key):
                    owner.recovery.endKnockdown(key)
                case let .stands(key):
                    game.streamer.actors.raiseFallenActor(key)
                }
            }
        }
    }
}

extension RagdollWorldAdapter: RagdollSessionWorld {}

extension RagdollWorldAdapter: RagdollWorldPort {}
