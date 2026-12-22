// What the local map's image pass needs: the fog as a grid of vertex alphas over the
// map, drawn smooth between the vertices. See docs/skyrim/ui/local-map.md.

import simd

/// The fog over the local map: `columns` by `rows` vertices, `spacing` apart from
/// `origin` in world units, each with its alpha, 255 for full fog.
nonisolated public struct LocalMapFogGrid: Equatable, Sendable {
    public let origin: SIMD2<Float>
    public let spacing: SIMD2<Float>
    public let columns: Int
    public let rows: Int
    /// Row by row from the south-west vertex.
    public let alphas: [UInt8]

    public init(
        origin: SIMD2<Float>,
        spacing: SIMD2<Float>,
        columns: Int,
        rows: Int,
        alphas: [UInt8]
    ) {
        self.origin = origin
        self.spacing = spacing
        self.columns = columns
        self.rows = rows
        self.alphas = alphas
    }

    /// The vertex alpha for `seen` of the 4 squares touching it: `1 - 0.25 n`.
    public static func alpha(seen: Int) -> UInt8 {
        UInt8(clamping: 255 - (255 * min(max(seen, 0), 4) + 2) / 4)
    }
}

/// The local map's grey edge look over the scene, and its fog.
nonisolated public struct LocalMapLook: Equatable, Sendable {
    /// Nil draws no fog.
    public var fog: LocalMapFogGrid?
    /// A world with fixed dimensions shows its map without the land.
    public var hidesLand: Bool

    public init(fog: LocalMapFogGrid?, hidesLand: Bool = false) {
        self.fog = fog
        self.hidesLand = hidesLand
    }
}
