import Foundation
public import OpenSkyFormatsESM
import simd

nonisolated public struct WorldMapLimits: Equatable, Sendable {
    public static let cellSize: Float = 4096

    /// South-west and north-east corners in world units.
    public var minimum: SIMD2<Float>
    public var maximum: SIMD2<Float>
    public var minHeight: Float
    public var maxHeight: Float
    /// Degrees down from the horizon at the start.
    public var initialPitch: Float

    public init(
        minimum: SIMD2<Float>, maximum: SIMD2<Float>, minHeight: Float, maxHeight: Float,
        initialPitch: Float
    ) {
        self.minimum = simd_min(minimum, maximum)
        self.maximum = simd_max(minimum, maximum)
        self.minHeight = min(minHeight, maxHeight)
        self.maxHeight = max(minHeight, maxHeight)
        self.initialPitch = initialPitch
    }

    /// The middle of the usable area, where the camera starts without a player marker.
    public var centre: SIMD2<Float> {
        (minimum + maximum) / 2
    }

    /// The usable area from the NW and SE cells. Missing camera values fall back
    /// to the Tamriel values, measured from Skyrim.esm (docs/skyrim/ui/world-map.md).
    public init(map: WorldspaceMapData) {
        let northWest = SIMD2<Float>(Float(map.northWestCell.x), Float(map.northWestCell.y + 1))
        let southEast = SIMD2<Float>(Float(map.southEastCell.x + 1), Float(map.southEastCell.y))
        self.init(
            minimum: SIMD2(northWest.x, southEast.y) * Self.cellSize,
            maximum: SIMD2(southEast.x, northWest.y) * Self.cellSize,
            minHeight: map.cameraMinHeight ?? 50000, maxHeight: map.cameraMaxHeight ?? 80000,
            initialPitch: map.cameraInitialPitch ?? 50
        )
    }
}

/// How wide the map's view opens.
nonisolated public struct MapLens: Equatable, Sendable {
    /// The view's half height at a distance of 1.
    public var slope: Float
    /// Width over height.
    public var aspectRatio: Float

    public init(fieldOfView: Float, aspectRatio: Float) {
        slope = tan(fieldOfView / 2)
        self.aspectRatio = aspectRatio
    }
}

/// The world map's camera: it turns in place, follows the land under it, and moves over the
/// map (docs/skyrim/ui/world-map.md#zoom).
nonisolated public struct WorldMapCamera: Equatable, Sendable {
    /// Each opening starts here.
    public static let openingZoomLevel: Float = 0.25
    /// The soft limits, in degrees: from the `MNAM` initial pitch, and from north.
    public static let pitchRange: Float = 30
    public static let yawRange: Float = 40
    /// Units a second, at zoom values 0 and 1.
    static let panSpeeds: SIMD2<Float> = [60000, 75000]
    /// The longest frame the turn and the land height count, in seconds.
    public static let longestFrame: Float = 0.033

    public let limits: WorldMapLimits
    /// The map point the camera was placed for, inside the limits. The screen centre leaves
    /// it when the camera zooms or turns.
    public private(set) var focus: SIMD2<Float>
    /// 0 at the `MNAM` minimum height, 1 at the maximum; above 1 only over falling land.
    public private(set) var zoomLevel = Self.openingZoomLevel
    /// Degrees down from the horizon.
    public private(set) var pitch: Float
    /// Degrees to the right of north.
    public private(set) var yaw: Float = 0
    /// The smoothed land height under the camera; nil until the first reading, which it takes
    /// as it is.
    private var smoothedLand: Float?
    public var ground: Float {
        smoothedLand ?? 0
    }

    /// How far the camera stands south of `focus`, fixed at the opening.
    private let setBack: Float

    public init(limits: WorldMapLimits, focus: SIMD2<Float>) {
        self.limits = limits
        self.focus = simd_clamp(focus, limits.minimum, limits.maximum)
        pitch = min(max(limits.initialPitch, -90), 90)
        let height = limits.minHeight + Self.openingZoomLevel
            * (limits.maxHeight - limits.minHeight)
        setBack = Self.reach(height: height, pitch: pitch)
    }

    /// Linear in the zoom level, between the `MNAM` heights, over the land.
    public var height: Float {
        limits.minHeight + zoomLevel * (limits.maxHeight - limits.minHeight) + ground
    }

    /// Units a second at full input.
    public var panSpeed: Float {
        Self.panSpeeds.x + zoomLevel * (Self.panSpeeds.y - Self.panSpeeds.x)
    }

    /// Moves over the map by seconds of full input, x to the right and y up on the screen.
    public mutating func pan(by input: SIMD2<Float>) {
        let length = simd_length(input)
        guard length > 0 else { return }
        let cut = length > 1 ? input / length : input
        let step = Self.turned(cut, yaw: yaw) * panSpeed
        focus = simd_clamp(focus + step, limits.minimum, limits.maximum)
    }

    /// Zoom level per second of one full input: `fMapWorldZoomSpeed` 2, and for the wheel
    /// also the mouse zoom multiplier 2. The input is scaled by the frame time.
    public static func zoomRate(gamepad: Bool) -> Float {
        gamepad ? 2 : 4
    }

    /// Positive zooms in, in zoom level.
    public mutating func zoom(by amount: Float) {
        zoomLevel = min(max(zoomLevel - amount, 0), max(zoomLevel, 1))
    }

    /// Turns by degrees, `yaw` to the right and `pitch` down. A step that moves further from
    /// the middle shrinks as it nears the soft limit.
    public mutating func turn(yaw yawStep: Float, pitch pitchStep: Float) {
        yaw += Self.softened(yawStep, offset: yaw, range: Self.yawRange)
        let step = Self.softened(
            pitchStep, offset: pitch - limits.initialPitch, range: Self.pitchRange
        )
        pitch = min(max(pitch + step, -90), 90)
    }

    /// Moves the smoothed land height towards `land`. The zoom level changes the other way,
    /// so the camera keeps its height while the level stays above 0.
    public mutating func follow(land: Float, frameTime: Float) {
        guard let ground = smoothedLand else {
            smoothedLand = land
            return
        }
        let share = min(max(4 * min(frameTime, Self.longestFrame), 0), 1)
        let rise = (land - ground) * share
        smoothedLand = ground + rise
        let range = limits.maxHeight - limits.minHeight
        guard range > 0 else { return }
        zoomLevel = max(zoomLevel - rise / range, 0)
    }

    /// The camera position: over the focus, back by the distance fixed at the opening.
    public var eye: SIMD3<Float> {
        SIMD3(focus.x, focus.y - setBack, height)
    }

    /// The point at the height of the land in the middle of the screen.
    public var lookAt: SIMD3<Float> {
        let reach = Self.reach(height: height - ground, pitch: pitch)
        let along = Self.turned(SIMD2(0, reach), yaw: yaw)
        return SIMD3(eye.x + along.x, eye.y + along.y, ground)
    }

    /// The screen centre on the map.
    public var centre: SIMD2<Float> {
        SIMD2(lookAt.x, lookAt.y)
    }

    /// The place on the map under a screen point, -1 to 1 from the middle with y up, for a
    /// view of `lens`. Nil above the horizon.
    public func place(under point: SIMD2<Float>, lens: MapLens) -> SIMD2<Float>? {
        let radians = pitch * .pi / 180
        let side = point.x * lens.slope * lens.aspectRatio
        let rise = point.y * lens.slope
        let drop = sin(radians) - rise * cos(radians)
        guard drop > 0.001 else { return nil }
        let ahead = cos(radians) + rise * sin(radians)
        let reach = (height - ground) / drop
        let step = Self.turned(SIMD2(side, ahead) * reach, yaw: yaw)
        return SIMD2(eye.x, eye.y) + step
    }

    private static func softened(_ step: Float, offset: Float, range: Float) -> Float {
        guard step * offset > 0 else { return step }
        return step * max(1 - abs(offset) / range, 0)
    }

    /// The level distance at which a view from `height` meets the ground. A view at or above
    /// the horizon never meets it, so the steepness stops at one degree.
    private static func reach(height: Float, pitch: Float) -> Float {
        height / tan(min(max(pitch, 1), 89.9) * .pi / 180)
    }

    /// A step on the screen as a step on the map, for a view turned `yaw` degrees right.
    private static func turned(_ step: SIMD2<Float>, yaw: Float) -> SIMD2<Float> {
        let radians = yaw * .pi / 180
        let (sine, cosine) = (sin(radians), cos(radians))
        return SIMD2(step.x * cosine + step.y * sine, step.y * cosine - step.x * sine)
    }
}
