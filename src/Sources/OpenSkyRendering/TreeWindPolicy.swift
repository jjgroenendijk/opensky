// The game's leaf motion distances and bone wind
// (docs/skyrim/world/trees.md#the-games-tree-motion).

nonisolated public enum TreeWindPolicy {
    /// Camera distance where leaves start to slow down, and where they stand still.
    public static let leafDampenStart: Float = 3600
    public static let leafDampenEnd: Float = 4600
    /// The fixed wind the bones of a skinned tree turn across; the shader holds it too.
    public static let boneWind = SIMD3<Float>(0, 1, 0)
}
