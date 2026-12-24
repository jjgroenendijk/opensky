// The edge of the playable world: a border region's outline keeps the player inside.
// See docs/skyrim/world/walk-mode.md#border-regions.

import simd

/// Puts the player, or the mount it rides, back inside the border regions of one worldspace.
nonisolated public struct BorderHold: Sendable {
    /// The HUD drops a repeat of its line while the last one is no older than this.
    static let noticeSeconds: Float = 5

    let outlines: [[SIMD2<Float>]]
    /// Where the tested actor last stood inside an outline.
    public private(set) var lastGoodPlace: SIMD3<Float>?
    private var secondsSinceNotice = Float.infinity

    public init(outlines: [[SIMD2<Float>]]) {
        self.outlines = outlines
    }

    /// Tests the actor once per player update, after its move by `dt` seconds.
    public mutating func check(
        feet: SIMD3<Float>, isSupported: Bool, dt: Float
    ) -> BorderCheck {
        secondsSinceNotice += dt
        guard !outlines.isEmpty, !contains(SIMD2(feet.x, feet.y)) else {
            lastGoodPlace = feet
            return BorderCheck()
        }
        var check = BorderCheck()
        check.showsNotice = secondsSinceNotice > Self.noticeSeconds
        if check.showsNotice {
            secondsSinceNotice = 0
        }
        // The height goes back only with ground support, so a jump keeps its own.
        check.place = lastGoodPlace.map { SIMD3($0.x, $0.y, isSupported ? $0.z : feet.z) }
        return check
    }

    private func contains(_ point: SIMD2<Float>) -> Bool {
        outlines.contains { Self.contains(point, outline: $0) }
    }

    /// Even-odd test: a ray towards +x crosses the outline an odd number of times.
    static func contains(_ point: SIMD2<Float>, outline: [SIMD2<Float>]) -> Bool {
        var inside = false
        var previous = outline.last ?? point
        for current in outline {
            if (current.y > point.y) != (previous.y > point.y) {
                let crossX = current.x + (point.y - current.y) / (previous.y - current.y)
                    * (previous.x - current.x)
                if point.x < crossX {
                    inside.toggle()
                }
            }
            previous = current
        }
        return inside
    }
}

/// What one test at the border asks for.
nonisolated public struct BorderCheck: Equatable, Sendable {
    /// Where the actor goes back to; nil leaves it where it is.
    public var place: SIMD3<Float>?
    /// The HUD shows "You cannot go that way." now.
    public var showsNotice = false
}
