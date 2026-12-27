// What a live hazard shows and how it turns. See docs/skyrim/magic/hazard-looks.md.

public import OpenSkyFormatsESM
public import simd

/// The model, light, and sound a `HAZD` names.
nonisolated public struct HazardLook: Equatable, Sendable {
    public var model: String?
    public var light: ReferenceKey?
    public var sound: ReferenceKey?

    public init(
        model: String? = nil, light: ReferenceKey? = nil, sound: ReferenceKey? = nil
    ) {
        self.model = model
        self.light = light
        self.sound = sound
    }
}

/// One hazard that lives now, as the effects show it.
nonisolated public struct ShownHazard: Equatable, Sendable {
    public let id: ReferenceKey
    public let look: HazardLook
    public let transform: simd_float4x4
    /// A placed hazard goes at once. A spawned one plays its end first.
    public let playsEnd: Bool

    public init(_ hazard: ActiveHazard, look: HazardLook) {
        id = hazard.id
        self.look = look
        transform = hazard.transform
        playsEnd = hazard.source == .spawned
    }

    public var position: SIMD3<Float> {
        SIMD3(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
    }
}

/// The surface a hazard was made on, for the flag "align to impact normal".
nonisolated public struct HazardSurface: Equatable, Sendable {
    public let normal: SIMD3<Float>
    /// The way of a guide trail, which the model's Y follows. Nil for an impact.
    public var path: SIMD3<Float>?

    public init(normal: SIMD3<Float>, path: SIMD3<Float>? = nil) {
        self.normal = normal
        self.path = path
    }

    /// The model's turn, with its Z along the normal; nil for a normal without a length.
    public var rotation: simd_float3x3? {
        let length = simd_length(normal)
        guard length > 0, length.isFinite else { return nil }
        let up = normal / length
        let forward = path.flatMap { Self.flattened($0, onto: up) } ?? Self.across(up)
        return simd_float3x3(columns: (simd_cross(forward, up), forward, up))
    }

    /// `path` made flat to the surface; nil when it runs along the normal.
    private static func flattened(_ path: SIMD3<Float>, onto up: SIMD3<Float>) -> SIMD3<Float>? {
        let flat = path - up * simd_dot(path, up)
        let length = simd_length(flat)
        guard length > smallestPath, length.isFinite else { return nil }
        return flat / length
    }

    private static let smallestPath: Float = 1e-4

    /// The model Y of an impact, from the smallest part of the normal.
    private static func across(_ up: SIMD3<Float>) -> SIMD3<Float> {
        let size = simd_abs(up)
        let helper: SIMD3<Float> = if size.x <= size.y, size.x <= size.z {
            SIMD3(0, -up.z, up.y)
        } else if size.y <= size.z {
            SIMD3(-up.z, 0, up.x)
        } else {
            SIMD3(-up.y, up.x, 0)
        }
        return simd_normalize(simd_cross(helper, up))
    }
}

/// A hazard whose model is in the world, also while it plays its end.
nonisolated public struct LiveHazard: Equatable, Sendable {
    /// Above the ids of effects, projectiles, beams, and flames.
    private static let instanceBase = (1 << 30) + (1 << 29) + (1 << 28)

    /// Its instance id among the drawn effect models.
    public let instanceID: Int
    public var shown: ShownHazard
    /// How much of its light's fade value is gone.
    public var lightLoss: Float = 0

    public init(number: Int, shown: ShownHazard) {
        instanceID = Self.instanceBase + number
        self.shown = shown
    }

    public var id: ReferenceKey {
        shown.id
    }
}

/// What changed for the hazards in one update.
nonisolated public struct HazardLookChanges: Equatable, Sendable {
    /// The hazards whose sound starts now.
    public var started: [ShownHazard] = []
    /// The hazards whose sound stops now.
    public var stopped: [ShownHazard] = []
    /// The hazards whose graph gave `EndAnim`, so they go now.
    public var ended: [ReferenceKey] = []

    public init() {}
}
