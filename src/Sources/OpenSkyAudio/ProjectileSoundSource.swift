// The sound a projectile plays in flight, its `PROJ` `DATA` sound. See
// docs/skyrim/formats/projectiles.md.

public import OpenSkyFormatsESM
import simd

/// One projectile in the air whose flight sound should play this frame.
nonisolated public struct ProjectileSoundSource: Equatable, Sendable {
    /// The projectile's id, which stays the same for its whole flight.
    public var id: Int
    /// The descriptor, in the load-order FormID space.
    public var sound: FormID
    public var position: SIMD3<Float>
    /// The player fired it, so the sound stays on the projectile with no fly-by.
    public var firedByPlayer: Bool
    /// An arrow or a bolt stops its sound when it hits; other projectiles release it.
    public var isArrow: Bool

    public init(
        id: Int, sound: FormID, position: SIMD3<Float>, firedByPlayer: Bool, isArrow: Bool
    ) {
        self.id = id
        self.sound = sound
        self.position = position
        self.firedByPlayer = firedByPlayer
        self.isArrow = isArrow
    }
}

/// When a fly-by may move a projectile's sound, from the `SNDR`'s output model.
nonisolated public enum ProjectileFlyByRange: Equatable, Sendable {
    /// No output model.
    case never
    /// An output model that does not attenuate with distance.
    case always
    /// The output model's maximum distance.
    case within(Float)

    public init(outputModel: OutputModelProfile?) {
        guard let outputModel else {
            self = .never
            return
        }
        self = outputModel.attenuation.map { .within($0.maximumDistance) } ?? .always
    }

    func holds(_ distance: Float) -> Bool {
        switch self {
        case .never: false
        case .always: true
        case let .within(range): distance < range
        }
    }
}

nonisolated public enum ProjectileFlyBy {
    /// The point nearest the listener on the line through this frame's flight. The line is not
    /// clamped to the step, so the point can lie ahead of the projectile or behind it.
    public static func point(
        from previous: SIMD3<Float>, to current: SIMD3<Float>, listener: SIMD3<Float>
    ) -> SIMD3<Float> {
        let flight = current - previous
        let length = simd_length_squared(flight)
        guard length > 1e-6 else { return current }
        return previous + flight * (simd_dot(listener - previous, flight) / length)
    }

    /// Where a fly-by puts the sound this frame, or nil when the projectile's own position
    /// holds it: a shot of the player's, a first frame, or a listener out of range.
    public static func position(
        of source: ProjectileSoundSource, previous: SIMD3<Float>?, listener: SIMD3<Float>,
        range: ProjectileFlyByRange
    ) -> SIMD3<Float>? {
        guard !source.firedByPlayer, let previous else { return nil }
        let nearest = point(from: previous, to: source.position, listener: listener)
        return range.holds(simd_distance(nearest, listener)) ? nearest : nil
    }
}
