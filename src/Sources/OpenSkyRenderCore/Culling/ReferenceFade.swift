// Distance fades of placed references, from the game's `[LOD] fLODFadeOutMultActors`,
// `fLODFadeOutMultItems`, and `fLODFadeOutMultObjects`. A larger object stays
// visible farther away. docs/skyrim/rendering/game-world-effects.md#reference-fades has the rule.

import simd

/// Which fade multiplier a reference follows. Raw values are what the cull shader reads.
nonisolated public enum ReferenceFadeCategory: UInt32, Sendable {
    /// Terrain, LOD, water, and anything else that never fades by distance.
    case none = 0
    case actor = 1
    case item = 2
    case object = 3
    /// A reference with record flag 0x10000, which has a fixed range of its own.
    case distant = 4
    /// A tree: it never fades, and its surface detail goes by the object multiplier.
    case tree = 5
    /// Record flag 0x8000: it never fades out, and no option moves its surface detail.
    case visibleWhenDistant = 6
}

nonisolated public struct ReferenceFadeDistances: Equatable, Sendable {
    /// Where a `distant` reference starts to fade and ends, whatever its size
    /// (docs/skyrim/rendering/object-fade.md#the-distance).
    public static let distantRange: ClosedRange<Float> = 90000 ... 150_000
    /// The game's default `uGridsToLoad`.
    public static let defaultGridsToLoad: Float = 5
    /// `fLODBoundRadiusMult`: the end distance is at most this many bound radii.
    public static let boundRadiusMultiplier: Float = 10
    /// `fLODFadeOutPercent`: the start distance as a share of the end distance.
    public static let startShare: Float = 0.6
    /// `iFadeNodeMinNearDistance`; the end then stays at least twice as far.
    public static let minimumStart: Float = 500
    /// The game fades a reference out once it passes this share of its start-to-end range,
    /// and back in below `fadeInShare`.
    public static let fadeOutShare: Float = 0.7
    public static let fadeInShare: Float = 0.3
    /// The game divides the camera's field of view by this to scale every distance.
    /// OpenSky's default view stands for it, so the default view fades as the game's.
    public static let cameraFactorFieldOfView = FirstPersonCamera.defaultFOVYRadians
    /// The surface detail for each unit of distance of an object that no option moves.
    public static let fixedDetailPerUnit: Float = 0.2 / 7200
    public static let off = Self(actors: 0, items: 0, objects: 0)

    /// The game's multipliers; 0 never fades that category.
    public let actors: Float
    public let items: Float
    public let objects: Float
    /// The distance from the middle of a cell to the edge of the loaded grid: the
    /// farthest a reference's own end distance reaches before the multiplier.
    public let gridReach: Float

    public init(
        actors: Double, items: Double, objects: Double,
        gridsToLoad: Float = ReferenceFadeDistances.defaultGridsToLoad
    ) {
        func multiplier(_ value: Double) -> Float {
            value.isFinite && value > 0 ? Float(min(value, 1000)) : 0
        }
        self.actors = multiplier(actors)
        self.items = multiplier(items)
        self.objects = multiplier(objects)
        let grids = gridsToLoad.isFinite ? min(max(gridsToLoad, 1), 99) : Self.defaultGridsToLoad
        gridReach = 2048 * (grids - 1)
    }

    /// What the distance to the camera is multiplied by: a wider view fades nearer.
    public static func cameraFactor(fovYRadians: Float) -> Float {
        guard fovYRadians.isFinite, fovYRadians > 0 else { return 1 }
        return fovYRadians / cameraFactorFieldOfView
    }

    /// The distance fade of a refracted actor whose sphere is `distance` from the camera: 1
    /// near, 0 past the end (docs/skyrim/camera/actor-camera-fade.md#the-bend-image).
    public func actorRefractionFade(distance: Float, cameraFactor: Float) -> Float {
        let detail = distance * (actors > 0 ? cameraFactor / actors : 0.2) / 7200
        return simd_clamp((0.030 - detail) / 0.005, 0, 1)
    }

    /// A tree's level of detail value for each unit between the camera and the tree
    /// (docs/skyrim/world/trees.md#bones).
    public func treeDetailPerUnit(cameraFactor: Float) -> Float {
        (objects > 0 ? cameraFactor / objects : 0.2) / 7200
    }

    /// The measure the decal and highlight fades of a whole object go by; 0 never fades
    /// (docs/skyrim/rendering/object-fade.md#surface-detail).
    public func surfaceDetail(
        _ category: ReferenceFadeCategory, bounds: ReferenceFadeBounds
    ) -> Float {
        guard category != .none else { return 0 }
        let multiplier = category == .tree ? objects : multiplier(category)
        return bounds.distance * (multiplier > 0 ? 1 / multiplier : 0.2) / 7200
    }

    /// The share of its opacity a lit decal shape has lost to its distance, 0 to 1.
    public static func decalFade(detail: Float) -> Float {
        simd_clamp((detail - 0.45) / 0.05, 0, 1)
    }

    /// The share of its highlight and reflection a lit shape has lost, 0 to 1.
    public static func highlightFade(detail: Float) -> Float {
        simd_clamp((detail - 0.09) / 0.01, 0, 1)
    }

    public var isOn: Bool {
        actors > 0 || items > 0 || objects > 0
    }

    public func multiplier(_ category: ReferenceFadeCategory) -> Float {
        switch category {
        case .none, .tree, .visibleWhenDistant: 0
        case .actor: actors
        case .item: items
        case .object: objects
        case .distant: 1
        }
    }

    /// Below the lower end a reference fades in, past the upper end it fades out; nil when
    /// it never fades.
    /// docs/opensky/rendering/graphics-options.md#reference-fade has the rule.
    public func band(_ category: ReferenceFadeCategory, radius: Float) -> ClosedRange<Float>? {
        let multiplier = multiplier(category)
        guard multiplier > 0 else { return nil }
        var end = gridReach - radius
        if radius > 0.0001 {
            end = min(end, Self.boundRadiusMultiplier * radius)
        }
        var start = Self.startShare * end
        if start < Self.minimumStart {
            start = Self.minimumStart
            end = max(2 * Self.minimumStart, end)
        }
        if category == .distant {
            (start, end) = (Self.distantRange.lowerBound, Self.distantRange.upperBound)
        }
        let span = end - start
        return multiplier * (start + Self.fadeInShare * span)
            ... multiplier * (start + Self.fadeOutShare * span)
    }

    /// Steps `state` by `seconds`; nil when the reference never fades. A reference seen
    /// for the first time, or not stepped on the frame before, takes its end state at
    /// once.
    public func step(
        _ category: ReferenceFadeCategory,
        bounds: ReferenceFadeBounds,
        state: (last: ReferenceFadeState, framesSince: Int)?,
        seconds: Float
    ) -> ReferenceFadeState? {
        guard let band = band(category, radius: bounds.radius) else { return nil }
        let distance = bounds.distance
        guard var next = state?.last else {
            return ReferenceFadeState(distance: distance, band: band)
        }
        next.advance(distance: distance, band: band, seconds: seconds)
        if let state, state.framesSince > 1 {
            next.finish()
        }
        return next
    }

    /// x actors, y items, z objects: the multipliers; w the grid reach.
    public var shaderScales: SIMD4<Float> {
        SIMD4(actors, items, objects, gridReach)
    }
}

/// One reference's timed fade: past its band it fades out over 2 seconds, and back
/// inside it fades in over 1.2 seconds. Between the two ends it keeps its direction.
nonisolated public struct ReferenceFadeState: Equatable, Sendable {
    public static let fadeOutSeconds: Float = 2
    public static let fadeInSeconds: Float = 1.2

    /// 0 whole, up to 1 gone.
    public private(set) var amount: Float
    public private(set) var fadingOut: Bool

    /// The most one frame moves the fade.
    public static let largestStep: Float = 0.1

    /// A reference without a fade state shows only inside the band's near end.
    public init(distance: Float, band: ClosedRange<Float>) {
        fadingOut = distance >= band.lowerBound
        amount = fadingOut ? 1 : 0
    }

    /// Jumps to the end of the running fade.
    mutating func finish() {
        amount = fadingOut ? 1 : 0
    }

    /// Faded out completely, so not drawn.
    var isGone: Bool {
        fadingOut && amount >= 1
    }

    /// The dissolve the shaders take: 0 whole, up to 1 gone; nil when not drawn.
    public var dissolve: Float? {
        isGone ? nil : amount
    }

    public mutating func advance(distance: Float, band: ClosedRange<Float>, seconds: Float) {
        if distance >= band.upperBound {
            fadingOut = true
        } else if distance <= band.lowerBound {
            fadingOut = false
        }
        let step = seconds.isFinite ? max(0, seconds) : 0
        amount = fadingOut
            ? min(1, amount + min(step / Self.fadeOutSeconds, Self.largestStep))
            : max(0, amount - min(step / Self.fadeInSeconds, Self.largestStep))
    }
}

/// A reference's bound radius and its centre's distance from the camera.
nonisolated public struct ReferenceFadeBounds: Equatable, Sendable {
    public let radius: Float
    public let distance: Float

    /// `cameraFactor` scales the distance (`ReferenceFadeDistances.cameraFactor`).
    public init(
        lower: SIMD3<Float>, upper: SIMD3<Float>, viewer: SIMD3<Float>, cameraFactor: Float = 1
    ) {
        radius = simd_length(upper - lower) * 0.5
        distance = simd_distance((lower + upper) * 0.5, viewer) * cameraFactor
    }
}
