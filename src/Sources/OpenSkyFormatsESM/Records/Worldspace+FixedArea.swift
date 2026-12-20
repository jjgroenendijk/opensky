// The area a fixed-dimensions world (DATA 0x40 with WCTR) keeps a travelling player in
// (docs/skyrim/formats/world-records.md#how-the-game-uses-the-worldspace-extras).

import simd

nonisolated extension Worldspace {
    /// The game's default `uGridsToLoad`, the loaded grid the area is half of.
    public static let defaultGridsToLoad = 5

    /// The `WCTR` centre cell when the world has fixed dimensions; nil when it has none.
    public var fixedAreaCentre: SIMD2<Int16>? {
        flags.contains(.fixedDimensions) ? details.fixedCenter : nil
    }

    /// `position` when it is inside the area, else `WCTR × 4096` on x and y with z kept.
    public func clampedToFixedArea(
        _ position: SIMD3<Float>, gridsToLoad: Int = defaultGridsToLoad
    ) -> SIMD3<Float> {
        Self.clamped(position, centre: fixedAreaCentre, gridsToLoad: gridsToLoad)
    }

    public static func clamped(
        _ position: SIMD3<Float>, centre: SIMD2<Int16>?, gridsToLoad: Int = defaultGridsToLoad
    ) -> SIMD3<Float> {
        guard let centre else { return position }
        let half = Float(gridsToLoad >> 1)
        let cell = (SIMD2(position.x, position.y) / 4096).rounded(.down)
        let away = abs(cell - SIMD2(Float(centre.x), Float(centre.y)))
        guard away.x > half || away.y > half else { return position }
        return SIMD3(Float(centre.x) * 4096, Float(centre.y) * 4096, position.z)
    }
}
