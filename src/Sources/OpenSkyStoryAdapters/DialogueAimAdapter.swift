// Reads what the dialogue aim point rule needs from the session
// (docs/skyrim/camera/dialogue.md#the-turn-to-the-speaker).

public import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

/// What `DialogueAimAdapter` reads.
public protocol DialogueAimHost: AnyObject, SendableMetatype {
    var combatRecords: (any CombatRecordsPort)? { get }
    var menuWorld: any MenuWorldPort { get }
    var streamer: any CellStreamerPort { get }
    var worldRecords: (any WorldRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
    func animatedPose(for key: ReferenceKey) -> [String: float4x4]?
}

/// Part of `DialogueWorldAdapter`: the speaker's aim point.
public struct DialogueAimAdapter {
    public let game: any DialogueAimHost
}

extension DialogueAimAdapter {
    /// The speaker's look-at node, else its head node, else 0.9 of its height above its feet.
    public func dialogueAimPoint(of actor: ReferenceKey) -> SIMD3<Float>? {
        let streamer = game.streamer
        guard
            let entry = streamer.referenceEntry(key: actor),
            let placed = entry.placedActor
        else { return nil }
        let override = streamer.npcTransform(for: actor)
        let feet = override?.position ?? placed.placement.position
        let scale = override?.scale ?? placed.scale
        let actorToWorld = MatrixMath.actorPlacement(
            position: feet, rotation: override?.drawnRotation ?? placed.placement.rotation,
            scale: scale
        )
        return DialogueAimPoint.point(of: DialogueAimPoint.Speaker(
            nodes: bodyPartNodes(of: actor), pose: game.animatedPose(for: actor), feet: feet,
            actorToWorld: actorToWorld, height: height(of: actor, base: placed.base) * scale
        ))
    }

    /// Whether so much of `actor` is under water that a talk with it does not open.
    public func isTooDeepToTalk(_ actor: ReferenceKey) -> Bool {
        let streamer = game.streamer
        guard let placed = streamer.referenceEntry(key: actor)?.placedActor else { return false }
        let override = streamer.npcTransform(for: actor)
        let feet = override?.position ?? placed.placement.position
        let share = ActorSubmersion.share(
            feetZ: feet.z,
            height: height(of: actor, base: placed.base) * (override?.scale ?? placed.scale),
            surface: streamer.collision.sampleWaterHeight(at: SIMD2(feet.x, feet.y))
        )
        return share >= ActorSubmersion.talkLimit
    }

    private func bodyPartNodes(of actor: ReferenceKey) -> [String] {
        guard
            let store = game.combatRecords?.presentationRecords?.bodyParts,
            let resolver = game.worldRecords?.actorValueBaselines?.resolver
        else { return [] }
        let race = game.menuWorld.race(of: actor).flatMap { resolver.races[$0.rawValue] }
        let fallback = DialogueAimPoint.defaultBodyParts
        let parts = race?.details.bodyPartData
            .flatMap { store.resolve($0, fromPlugin: resolver.pluginName) }
            ?? store.resolve(fallback.formID, fromPlugin: fallback.plugin)
        return DialogueAimPoint.nodeNames(
            of: (parts?.record.parts ?? []).map { ($0.nodeData?.partType, $0.nodeName) }
        )
    }

    /// The model height times the NPC and race heights; the caller applies the reference scale.
    private func height(of actor: ReferenceKey, base: FormID) -> Float {
        let baselines = game.worldRecords?.actorValueBaselines
        let resolver = baselines?.resolver
        let bounds = resolver?.templates.actors[base.rawValue]?.details.bounds
        let model = DialogueAimPoint.modelHeight(
            skeletonHalfExtents: game.streamer.actors.skeletonHalfExtents(of: actor),
            bounds: bounds.map { ($0.minimum.z, $0.maximum.z) }
        )
        guard let baselines, let resolver else { return model }
        let roll = game.worldState.leveledRoll(of: actor, base: base, with: baselines.leveling)
        return model * ActorIdentityRecords(resolver: resolver).heightScale(
            ofBase: base,
            roll: roll
        )
    }
}
