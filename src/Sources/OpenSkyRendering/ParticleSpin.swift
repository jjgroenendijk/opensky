// How a particle's spin angle advances. See docs/skyrim/formats/nif-particles.md, "Rotation".

/// The game's wrap of a spin angle, in radians.
nonisolated enum ParticleSpin {
    /// The angle after one update. Above 10 pi it starts again at 0; otherwise whole turns
    /// come off until it is 2 pi or less. A negative angle is never wrapped.
    static func advanced(_ angle: Float, by step: Float) -> Float {
        let next = angle + step
        if next > 10 * .pi {
            return 0
        }
        let turns = max((next / (2 * .pi)).rounded(.up) - 1, 0)
        return next - turns * 2 * .pi
    }
}
