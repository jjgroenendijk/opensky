import simd

/// How the player's drops in a row fan out instead of piling up
/// (docs/skyrim/items/dropped-items.md). An angle turns to the right, seen from above.
nonisolated public enum DropFan {
    /// Half the angle an item of 3D radius `radius` takes up at `distance`, in radians.
    public static func halfWidth(radius: Float, distance: Float) -> Float {
        guard distance > 0, radius > 0 else { return 0 }
        return asin(min(radius / distance, 1))
    }

    /// The angle of a drop after `kept`, what the drop before it left. The first drop, with
    /// nil, goes straight ahead.
    public static func turn(after kept: Float?, halfWidth: Float) -> Float {
        kept.map { wrapped($0 + halfWidth) } ?? 0
    }

    /// The angle a drop at `turn` leaves for the next one.
    public static func kept(turn: Float, halfWidth: Float) -> Float {
        wrapped(turn + halfWidth)
    }

    /// `direction` turned to the right by `turn`, its height unchanged.
    public static func turned(_ direction: SIMD3<Float>, by turn: Float) -> SIMD3<Float> {
        let cosine = cos(turn)
        let sine = sin(turn)
        return SIMD3(
            direction.x * cosine + direction.y * sine,
            direction.y * cosine - direction.x * sine,
            direction.z
        )
    }

    private static func wrapped(_ turn: Float) -> Float {
        turn.truncatingRemainder(dividingBy: 2 * .pi)
    }
}
