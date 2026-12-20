// The local map's straight-down view without perspective: which part of the loaded
// bounds it shows, at which zoom. See docs/skyrim/ui/local-map.md.

import Foundation
import simd

/// The local map's view over the loaded cells' bounds. It opens on the player at half
/// zoom, and its centre stays where the view still fits inside the bounds.
nonisolated public struct LocalMapCamera: Equatable, Sendable {
    /// `fMapLocalMinFrustumWidth`: the width at full zoom, in units.
    public static let minimumWidth: Float = 4000
    /// What an interior's bounds grow by on each side.
    public static let interiorMargin: Float = 2000
    /// The view's height is its width times this, a 16:9 view.
    public static let heightShare: Float = 0.5625
    /// The zoom each opening starts at.
    public static let openingZoom: Float = 0.5
    /// `fMapLocalMouseZoomSpeed` and `fMapLocalGamepadZoomSpeed`: zoom per input step.
    public static let mouseZoomSpeed: Float = 0.1
    public static let gamepadZoomSpeed: Float = 0.03
    /// How far above the bounds' top the eye sits. Without perspective the height changes
    /// nothing in the image; OpenSky keeps the eye close so distance fades leave the scene.
    static let eyeClearance: Float = 1000

    /// The bounds' corners on the ground, after the interior margin.
    public let minimum: SIMD2<Float>
    public let maximum: SIMD2<Float>
    /// The bounds' top, in units.
    public let top: Float
    /// The turn in radians, clockwise: the world direction of the view's up is
    /// `(sin north, cos north)`.
    public let north: Float
    /// 0 shows the bounds' whole width, 1 shows `minimumWidth`.
    public private(set) var zoom = Self.openingZoom
    public private(set) var centre: SIMD2<Float>

    public init(
        bounds: (min: SIMD3<Float>, max: SIMD3<Float>), interior: Bool, player: SIMD3<Float>,
        north: Float = 0
    ) {
        self.north = north
        let margin = SIMD2<Float>(repeating: interior ? Self.interiorMargin : 0)
        let low = simd_min(bounds.min, bounds.max)
        let high = simd_max(bounds.min, bounds.max)
        minimum = SIMD2(low.x, low.y) - margin
        maximum = SIMD2(high.x, high.y) + margin
        top = high.z
        centre = SIMD2(player.x, player.y)
        centre = clamped(centre)
    }

    /// The world direction of the view's up, and of its right.
    public var up: SIMD2<Float> {
        SIMD2(sin(north), cos(north))
    }

    public var right: SIMD2<Float> {
        SIMD2(cos(north), -sin(north))
    }

    /// The bounds' size across and up the turned view.
    public var turnedBoundsSize: SIMD2<Float> {
        let size = maximum - minimum
        let cosine = abs(cos(north))
        let sine = abs(sin(north))
        return SIMD2(cosine * size.x + sine * size.y, sine * size.x + cosine * size.y)
    }

    /// The width across the view: from the bounds' width down to `minimumWidth`.
    public var width: Float {
        Self.minimumWidth + (1 - zoom) * max(turnedBoundsSize.x - Self.minimumWidth, 0)
    }

    public var height: Float {
        width * Self.heightShare
    }

    public var eye: SIMD3<Float> {
        SIMD3(centre.x, centre.y, top + Self.eyeClearance)
    }

    /// Zooms in by a positive `amount` and out by a negative one, within 0 and 1.
    public mutating func zoom(by amount: Float) {
        zoom = min(max(zoom + amount, 0), 1)
        centre = clamped(centre)
    }

    /// Moves the centre by `offset` units along the view's right and up, within the bounds.
    public mutating func pan(by offset: SIMD2<Float>) {
        centre = clamped(centre + right * offset.x + up * offset.y)
    }

    /// On each turned axis the centre stays within half the bounds less half the view of
    /// the bounds' centre; a view wider than the bounds stays on that centre.
    private func clamped(_ point: SIMD2<Float>) -> SIMD2<Float> {
        let middle = (minimum + maximum) / 2
        let slack = simd_max(turnedBoundsSize / 2 - SIMD2(width, height) / 2, .zero)
        let offset = point - middle
        let turned = simd_clamp(
            SIMD2(simd_dot(offset, right), simd_dot(offset, up)), -slack, slack
        )
        return middle + right * turned.x + up * turned.y
    }
}
