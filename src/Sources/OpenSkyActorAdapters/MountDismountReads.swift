// The world a dismount reads for `MountWorldAdapter`: the room beside the mount, where the
// clip left the player's body, and the fall of a rider whose mount died
// (docs/skyrim/world/riding.md#the-test-before-the-player-gets-off).

import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkySessionInterface
import OpenSkyWorldState
import simd

/// What the end of a ride needs from the session.
@MainActor
public protocol MountDismountHost: AnyObject, SendableMetatype {
    var audio: any AudioPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var inventory: any InventoryPort { get }
    var ragdoll: any RagdollPort { get }
}

extension MountDismountHost {
    /// The rider of a mount that died falls, unless its race cannot be knocked down.
    func dropRider(_ rider: ReferenceKey) {
        guard effectsWorld.race(of: rider)?.flags.contains(.noKnockdowns) != true else { return }
        ragdoll.collapse(rider, downTime: ImpulseSettings.vanilla.knockdownTime)
    }
}

struct MountDismountReads {
    /// The bone that says where a rider's body is.
    static let bodyBone = "NPC COM [COM ]"

    let game: any MountWorldHost
    let candidateHost: any MountCandidateHost

    func race(of key: ReferenceKey) -> Race? {
        guard
            let base = game.streamer.residentActorEntry(key: key)?.placedActor?.base,
            let resolver = candidateHost.actorRecords?.actorValueBaselines?.resolver
        else { return nil }
        let identity = ActorIdentityRecords(resolver: resolver)
        return identity.race(ofBase: base).flatMap { identity.races[$0.rawValue] }
    }

    func dismountOffset(of key: ReferenceKey) -> SIMD3<Float> {
        race(of: key)?.details.properties?.mountOffsets?.steppingOff
            ?? RaceProperties.MountOffsets.fallbackDismount
    }

    func hasRoomToGetOff(at place: SIMD3<Float>) -> Bool {
        guard let session = game.gameSession, let room else { return true }
        return room.isFree(place, from: session.walkController.feetPosition)
    }

    /// The bone's x and y at the height of the player's root, on the ground when that is higher.
    func placeOfRider(offFlyingMount: Bool) -> SIMD3<Float>? {
        guard
            let session = game.gameSession, let body = session.playerBody,
            let bone = session.playerAnimation?.animatedBonesByName?[Self.bodyBone]
        else { return nil }
        let spot = body.transform * bone.columns.3
        let feet = SIMD3(spot.x, spot.y, body.transform.columns.3.z)
        guard !offFlyingMount else { return room?.placeUnderFlyingMount(feet) ?? feet }
        let land = session.motion.terrainSampler?(SIMD2(feet.x, feet.y))
            .flatMap { $0.isHidden ? nil : $0.height }
        return SIMD3(feet.x, feet.y, max(feet.z, land ?? feet.z))
    }

    /// The room test with the player's body; nil before the world has collision.
    private var room: DismountRoom? {
        guard let session = game.gameSession else { return nil }
        return DismountRoom(
            capsule: session.walkController.capsule,
            sampleGround: session.motion.terrainSampler ?? { _ in nil },
            collisionQuery: session.motion.collisionQuery ?? { _ in [] }
        )
    }
}
