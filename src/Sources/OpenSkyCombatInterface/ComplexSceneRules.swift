public import OpenSkyFormatsESM

/// Which hits of a complex scene draw no blood
/// (docs/skyrim/formats/body-parts.md#blood-around-a-hit).
nonisolated public enum ComplexSceneRules {
    /// More fighters than this lift the limit for a fight without the player.
    public static let fighterLimit = 4

    /// Whether a hit of `attacker` on `target` is tested against the camera distance.
    public static func testsDistance(
        attacker: ReferenceKey?, target: ReferenceKey, fighters: @autoclosure () -> Int
    ) -> Bool {
        guard let attacker, attacker != .player, target != .player else { return true }
        return fighters() <= fighterLimit
    }

    /// What the camera limit of the blood is divided by on a frame of `seconds`.
    public static func limitDivisor(seconds: Float) -> Float {
        seconds >= SlowFrameRules.slowSeconds ? 3 : 1
    }
}
