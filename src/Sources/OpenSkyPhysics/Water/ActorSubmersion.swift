// How much of an actor is under water, for the test that keeps a talk from opening
// (docs/skyrim/world/interaction.md#the-use-of-an-actor).

nonisolated public enum ActorSubmersion {
    /// From this share on, the talk does not open.
    public static let talkLimit: Float = 0.875

    /// The share of `height` over the feet that is under `surface`, 0 to 1. The pose of the
    /// actor plays no part.
    public static func share(feetZ: Float, height: Float, surface: Float?) -> Float {
        guard let surface, surface.isFinite, height > 0 else { return 0 }
        return min(max((surface - feetZ) / height, 0), 1)
    }
}
