// Where the body points of a loaded actor are now, for sight and light
// (docs/skyrim/ai/body-points.md).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

/// What `AIBodyPointsAdapter` reads from the session.
@MainActor
public protocol AIBodyPointsHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var aiRecords: (any AIRecordsPort)? { get }
    func animatedPose(for key: ReferenceKey) -> [String: float4x4]?
    var effectsWorld: any EffectsWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `AIWorldAdapter`, over its own narrow host.
public struct AIBodyPointsAdapter {
    public let game: any AIBodyPointsHost
}

extension AIBodyPointsAdapter {
    /// The points of the player, whose body is drawn apart from the cell's actors.
    public func playerPoints(status: any LocomotionStatusPort) -> ActorBodyPoints {
        let session = game.gameSession
        let feet = status.feetPosition
        let pose = session?.playerAnimation?.animatedBonesByName ?? [:]
        let nodes = pose.isEmpty ? BodyPointNodes() : nodes(of: .player)
        let scale = session?.playerBody.map { simd_length($0.transform.columns.2) } ?? 1
        let pivot = session?.rigs.thirdPersonPivot(feet: feet)
        var body = ActorBodyPoints.Body(
            feet: feet, eyeHeight: pivot.map { $0.z - feet.z } ?? 0,
            fullHeight: PlayerCapsule.standard.height * scale
        )
        body.isSneaking = status.gait == .sneak
        if let toWorld = session?.playerBody?.transform {
            body.headBone = nodes.head.flatMap { pose[$0] }.map { Self.place(of: toWorld * $0) }
            body.torsoBone = nodes.torso.flatMap { pose[$0] }.map { Self.place(of: toWorld * $0) }
        }
        return ActorBodyPoints(body)
    }

    /// The points of the NPC or creature `key` that stands at `feet`.
    public func points(of key: ReferenceKey, feet: SIMD3<Float>) -> ActorBodyPoints {
        let placed = game.streamer.referenceEntry(key: key)?.placedActor
        let frame = placed.map {
            game.streamer.drawnFrame(of: key, placed: $0.placement, scale: $0.scale)
        }
        let scale = frame?.scale ?? 1
        let isRigLoaded = game.gameSession?.playerFirstPersonRig != nil
        var body = ActorBodyPoints.Body(
            feet: feet, eyeHeight: ActorEyeHeight.actor(isFirstPersonLoaded: isRigLoaded) * scale,
            fullHeight: boxHeight(of: key, base: placed?.base) * scale
        )
        body.isSneaking = game.actorWorld.isSneaking(key)
        if let frame, let pose = game.animatedPose(for: key) {
            let nodes = nodes(of: key)
            body.headBone = nodes.head.flatMap { pose[$0] }
                .map { Self.place(of: frame.actorToWorld * $0) }
            body.torsoBone = nodes.torso.flatMap { pose[$0] }
                .map { Self.place(of: frame.actorToWorld * $0) }
        }
        return ActorBodyPoints(body)
    }

    private static func place(of bone: float4x4) -> SIMD3<Float> {
        SIMD3(bone.columns.3.x, bone.columns.3.y, bone.columns.3.z)
    }

    /// The skeleton's box, else the base record's bounds, else the human box.
    private func boxHeight(of key: ReferenceKey, base: FormID?) -> Float {
        let templates = game.aiRecords?.actorValueBaselines?.resolver?.templates
        let bounds = base.flatMap { templates?.actors[$0.rawValue]?.details.bounds }
        let height = DialogueAimPoint.modelHeight(
            skeletonHalfExtents: game.streamer.actors.skeletonHalfExtents(of: key),
            bounds: bounds.map { ($0.minimum.z, $0.maximum.z) }
        )
        return height > 0 ? height : PlayerCapsule.standard.height
    }

    /// The bones of the race's body part data, else of the default record.
    private func nodes(of key: ReferenceKey) -> BodyPointNodes {
        guard
            let records = game.aiRecords, let store = records.presentationRecords?.bodyParts,
            let plugin = records.actorValueBaselines?.resolver?.pluginName
        else { return BodyPointNodes() }
        let fallback = DialogueAimPoint.defaultBodyParts
        let parts = game.effectsWorld.race(of: key)?.details.bodyPartData
            .flatMap { store.resolve($0, fromPlugin: plugin) }
            ?? store.resolve(fallback.formID, fromPlugin: fallback.plugin)
        return BodyPointNodes(
            parts: (parts?.record.parts ?? []).map { ($0.nodeData?.partType, $0.vatsTarget) }
        )
    }
}
