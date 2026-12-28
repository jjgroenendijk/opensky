// Where an NPC's spell projectile starts and which way it leaves
// (docs/skyrim/formats/race-data.md, flag `0x10000`).

import Foundation
public import OpenSkyMagicInterface
public import simd

nonisolated public enum MagicCastNode: Sendable {
    /// The node a race that aims from its node casts from, before the hands.
    public static let head = "NPC Head MagicNode [Hmag]"
    public static let rightHand = "NPC R MagicNode [RMag]"
    /// The node a cast leaves from: the left hand for a dual cast, and the head for a shout,
    /// which no hand casts (docs/skyrim/combat/assist.md#where-the-shot-starts).
    public static func name(hand: SpellHand?, isDualCast: Bool) -> String {
        isDualCast ? SpellHand.left.magicNode : hand?.magicNode ?? head
    }

    /// Without a node, the start point is this share of the actor's height above its feet.
    public static let heightShare: Float = 0.7

    /// The start point and, for a race with `0x10000` and a node, the aim along the node's
    /// forward (+Y) axis. Without a node the start sits `heightShare` up the body.
    public static func launch(
        bones: [String: float4x4], aimsFromNode: Bool, feet: SIMD3<Float>, height: Float,
        node: String = rightHand
    ) -> (origin: SIMD3<Float>, direction: SIMD3<Float>?) {
        let names = aimsFromNode ? [head, node] : [node]
        guard let node = names.lazy.compactMap({ bones[$0] }).first else {
            return (feet + SIMD3(0, 0, heightShare * height), nil)
        }
        let origin = SIMD3(node.columns.3.x, node.columns.3.y, node.columns.3.z)
        guard aimsFromNode else { return (origin, nil) }
        let axis = SIMD3(node.columns.1.x, node.columns.1.y, node.columns.1.z)
        let length = simd_length(axis)
        return (origin, length > 0 ? axis / length : nil)
    }
}
