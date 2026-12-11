// The game's leaf motion distances (docs/rendering/trees.md#leaves).

nonisolated public enum TreeWindPolicy {
    /// Camera distance where leaves start to slow down, and where they stand still.
    public static let leafDampenStart: Float = 3600
    public static let leafDampenEnd: Float = 4600
}
