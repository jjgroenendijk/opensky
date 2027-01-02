// What the test for room before a pair reads: the halves the two graphs would start, and the
// collision around an actor's mark (docs/skyrim/animation/paired-animations.md#the-test-for-room).

import OpenSkyAIPackages
import OpenSkyBehavior
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension IdlePlacementAdapter {
    func pairedHalf(onEvent name: String, of actor: ReferenceKey) -> BehaviorSynchronizedMark? {
        let graph = actor == .player
            ? game.gameSession?.playerGraph : game.actorGraphWorld.graphInstance(of: actor)
        return graph?.pairedHalf(onEvent: name)
    }

    func hasRoom(for actor: ReferenceKey, at mark: PairedActorPose) -> Bool {
        guard let session = game.gameSession, let pose = pairedActorPose(of: actor) else {
            return true
        }
        let shape = actor == .player ? nil : bodyShape(of: actor)
        let room = DismountRoom(
            capsule: shape?.capsule ?? session.walkController.capsule,
            sampleGround: session.motion.terrainSampler ?? { _ in nil },
            collisionQuery: session.motion.collisionQuery ?? { _ in [] }
        )
        return room.isFree(
            mark: mark.feet, from: pose.feet, yaw: NPCYawMath.yaw(fromHeading: pose.heading),
            longBody: shape?.longBody
        )
    }

    /// The body the actor walks with.
    private func bodyShape(of actor: ReferenceKey) -> ActorBodyShape {
        let actors = game.streamer.actors
        return ActorBodyShape(
            halfExtents: actors.npcBodyHalfExtents?(actor),
            sizing: actors.npcBodySizing?(actor) ?? .creature,
            scale: (game.streamer.referenceEntry(key: actor)?.placedActor?.scale ?? 1)
                * (actors.npcHeightScale?(actor) ?? 1)
        )
    }
}
