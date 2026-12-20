// Where an NPC's arrow, bolt, or staff shot starts. See docs/skyrim/formats/item-records.md, the
// paragraph on launch nodes.

public import OpenSkyActorsInterface

nonisolated public enum NPCLaunchNode {
    /// The node a bow or staff user launches from, in its own 3D.
    public static let weapon = "Weapon"
    /// The node a crossbow user launches from.
    public static let crossbow = "NPC R MagicNode [RMag]"
    /// Without a node, a shot starts this far above the actor's position.
    public static let fallbackHeight: Float = 96

    public static func name(for hand: CombatHandType) -> String {
        hand == .crossbow ? crossbow : weapon
    }

    public static func origin(node: SIMD3<Float>?, feet: SIMD3<Float>) -> SIMD3<Float> {
        node ?? feet + SIMD3(0, 0, fallbackHeight)
    }
}
