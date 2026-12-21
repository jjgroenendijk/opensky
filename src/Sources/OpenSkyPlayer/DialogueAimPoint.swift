// The point a conversation's turn and look limits aim at
// (docs/skyrim/camera/dialogue.md#the-turn-to-the-speaker).

public import OpenSkyFormatsESM
public import simd

nonisolated public enum DialogueAimPoint {
    /// `BPND` part types.
    static let lookAtPart: UInt8 = 3
    static let headPart: UInt8 = 1
    /// The share of the actor's height above its feet when no node is found.
    static let heightShare: Float = 0.9
    /// `DefaultBodyPartData` in `Skyrim.esm`, for a race that names none.
    public static let defaultBodyParts = (plugin: "Skyrim.esm", formID: FormID(0x00001D))

    /// What the rule reads of one speaker.
    public struct Speaker {
        public let nodes: [String]
        public let pose: [String: float4x4]?
        public let feet: SIMD3<Float>
        public let actorToWorld: float4x4
        /// The model height times every scale, in world units.
        public let height: Float

        public init(
            nodes: [String], pose: [String: float4x4]?, feet: SIMD3<Float>,
            actorToWorld: float4x4, height: Float
        ) {
            self.nodes = nodes
            self.pose = pose
            self.feet = feet
            self.actorToWorld = actorToWorld
            self.height = height
        }
    }

    /// The look-at node's name, then the head node's; a later part of a type replaces an
    /// earlier one, and an empty name is skipped.
    public static func nodeNames(of parts: [(type: UInt8?, node: String?)]) -> [String] {
        var byType: [UInt8: String] = [:]
        for part in parts {
            guard let type = part.type else { continue }
            byType[type] = part.node
        }
        return [lookAtPart, headPart].compactMap { type in
            byType[type].flatMap { $0.isEmpty ? nil : $0 }
        }
    }

    /// The first named node found in the posed skeleton, else `heightShare` of the height
    /// above the feet.
    public static func point(of speaker: Speaker) -> SIMD3<Float> {
        if let pose = speaker.pose, let node = speaker.nodes.lazy.compactMap({ pose[$0] }).first {
            let world = speaker.actorToWorld * node
            return SIMD3(world.columns.3.x, world.columns.3.y, world.columns.3.z)
        }
        return speaker.feet + SIMD3(0, 0, heightShare * speaker.height)
    }

    /// The skeleton bound's height, else the base object's bounds height, before scale.
    public static func modelHeight(
        skeletonHalfExtents: SIMD3<Float>?, bounds: (bottom: Int16, top: Int16)?
    ) -> Float {
        if let skeletonHalfExtents {
            return 2 * skeletonHalfExtents.z
        }
        return bounds.map { Float($0.top) - Float($0.bottom) } ?? 0
    }
}
