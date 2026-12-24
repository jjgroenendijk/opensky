// Where a destruction stage's explosion goes off without a blast node: the centre of the
// model's bounding sphere, moved by a random amount on each axis, and never up.
// See docs/skyrim/scripting/papyrus-destruction.md#blast-nodes.

public import OpenSkyFormatsCore

nonisolated public enum StageBlastPlacement {
    /// The seed of the stream the random offsets draw from.
    public static let seed: UInt64 = 0x4445_5354

    /// `random` draws three numbers in 0 ..< 1.
    public static func position(in sphere: BoundingSphere, random: () -> Float) -> SIMD3<Float> {
        let offset = SIMD3(random() * 2 - 1, random() * 2 - 1, -random())
        return sphere.center + offset * sphere.radius
    }
}
