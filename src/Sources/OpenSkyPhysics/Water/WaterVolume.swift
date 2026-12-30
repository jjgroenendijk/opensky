// Water as boxes: a cell's water, a placed water activator, or a current plane's
// box. See docs/skyrim/physics/water-physics.md#where-the-boxes-come-from.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import simd

/// One water box in world space.
nonisolated public struct WaterVolume: Sendable {
    public let transform: float4x4
    public let halfExtents: SIMD3<Float>
    /// Nil for a current plane's box, which holds no swimmable water.
    public let surface: Float?
    public let currents: [WaterCurrent]
    public let waterType: FormID?
    /// `WATR` flag 0x1.
    public let isDangerous: Bool
    /// `WATR` `DATA`: the health an actor in it loses each second.
    public var damagePerSecond: Float = 0
    public let bounds: ModelBounds
    private let inverse: float4x4

    public init?(
        transform: float4x4, halfExtents: SIMD3<Float>, surface: Float?,
        currents: [WaterCurrent], waterType: FormID? = nil, isDangerous: Bool = false
    ) {
        guard halfExtents.min() > 0, abs(transform.determinant) > 1e-9 else { return nil }
        self.transform = transform
        self.halfExtents = halfExtents
        self.surface = surface
        self.currents = currents
        self.waterType = waterType
        self.isDangerous = isDangerous
        inverse = transform.inverse
        bounds = Self.worldBounds(transform: transform, halfExtents: halfExtents)
    }

    /// Inside the box, or below it when `ignoringTop` is set. A point above the
    /// surface still finds the surface this way, for the swim and splash tests.
    public func contains(_ point: SIMD3<Float>, ignoringTop: Bool = false) -> Bool {
        let local = inverse * SIMD4(point, 1)
        let extents = halfExtents
        guard abs(local.x) <= extents.x, abs(local.y) <= extents.y, local.z >= -extents.z
        else { return false }
        return ignoringTop || local.z <= extents.z
    }

    private static func worldBounds(
        transform: float4x4, halfExtents: SIMD3<Float>
    ) -> ModelBounds {
        let corners = ModelBounds(min: -halfExtents, max: halfExtents).corners.map {
            let world = transform * SIMD4($0, 1)
            return SIMD3(world.x, world.y, world.z)
        }
        return ModelBounds(
            min: corners.reduce(SIMD3(repeating: .infinity)) { simd_min($0, $1) },
            max: corners.reduce(SIMD3(repeating: -.infinity)) { simd_max($0, $1) }
        )
    }
}

/// What the water is at one point.
nonisolated public struct WaterReading: Equatable, Sendable {
    public var surface: Float
    public var current: SIMD3<Float>
    public var waterType: FormID?
    public var isDangerous: Bool
    /// `WATR` `DATA`: the health an actor in it loses each second.
    public var damagePerSecond: Float = 0
    /// The damage flag of the water type of the cell that holds the point, which a placed
    /// water does not change.
    public var isDangerousCell = false

    public init(
        surface: Float, current: SIMD3<Float> = .zero, waterType: FormID? = nil,
        isDangerous: Bool = false
    ) {
        self.surface = surface
        self.current = current
        self.waterType = waterType
        self.isDangerous = isDangerous
    }

    /// The share of an actor's height that must be under water for `endangers`.
    static let dangerousShare: Float = 0.01

    /// `IsInDangerousWater` (docs/skyrim/scripting/condition-functions-states.md).
    public func endangers(feet: Float, height: Float) -> Bool {
        isDangerousCell && wets(feet: feet, height: height)
    }

    /// Whether an actor counts as in this water.
    public func wets(feet: Float, height: Float) -> Bool {
        height > 0 && (surface - feet) / height >= Self.dangerousShare
    }
}

/// The water boxes of one cell.
nonisolated public struct WaterVolumeSet: Sendable {
    public let volumes: [WaterVolume]
    public let bounds: ModelBounds?
    private let index: BoundsSpatialIndex
    /// The square of the cell in cell units, nil for an interior.
    public var cell: SIMD2<Int32>?
    /// The damage flag of the cell's own water type.
    public var isDangerousCell = false

    public static let empty = WaterVolumeSet(volumes: [])

    public init(volumes: [WaterVolume]) {
        self.volumes = volumes
        index = BoundsSpatialIndex(bounds: volumes.map(\.bounds))
        bounds = volumes.dropFirst().reduce(volumes.first?.bounds) { merged, volume in
            merged.map {
                ModelBounds(
                    min: simd_min($0.min, volume.bounds.min), max: simd_max(
                        $0.max,
                        volume.bounds.max
                    )
                )
            }
        }
    }

    /// The boxes whose footprint holds `point`, whatever its height under the top.
    public func candidates(at point: SIMD3<Float>) -> [WaterVolume] {
        guard let bounds, Self.footprint(bounds, holds: point) else { return [] }
        let probe = ModelBounds(
            min: SIMD3(point.x, point.y, -.infinity), max: SIMD3(point.x, point.y, .infinity)
        )
        return index.query(overlapping: probe).map { volumes[$0] }
    }

    /// Whether the point is in the cell these boxes belong to.
    func isCell(at point: SIMD3<Float>, cellSize: Float) -> Bool {
        guard let cell else { return true }
        return cell.x == Int32((point.x / cellSize).rounded(.down))
            && cell.y == Int32((point.y / cellSize).rounded(.down))
    }

    private static func footprint(_ bounds: ModelBounds, holds point: SIMD3<Float>) -> Bool {
        point.x >= bounds.min.x && point.x <= bounds.max.x
            && point.y >= bounds.min.y && point.y <= bounds.max.y
    }
}

nonisolated extension Sequence<WaterVolume> {
    /// The highest surface over `point`, with the current at it. A current plane's box
    /// that holds the point blends its currents over that water's own.
    public func sample(at point: SIMD3<Float>) -> WaterReading? {
        var best: WaterVolume?
        var planes: [WaterCurrent] = []
        for volume in self where volume.contains(point, ignoringTop: volume.surface != nil) {
            guard let surface = volume.surface else {
                planes += volume.currents
                continue
            }
            if best?.surface.map({ surface > $0 }) ?? true {
                best = volume
            }
        }
        guard let best, let surface = best.surface else { return nil }
        let current = point.z <= surface ? (best.currents + planes).velocity(at: point) : .zero
        var reading = WaterReading(
            surface: surface, current: current, waterType: best.waterType,
            isDangerous: best.isDangerous
        )
        reading.damagePerSecond = best.damagePerSecond
        return reading
    }
}

nonisolated extension [WaterVolumeSet] {
    private static var cellSize: Float {
        4096
    }

    public func water(at point: SIMD3<Float>) -> WaterReading? {
        var reading = flatMap { $0.candidates(at: point) }.sample(at: point)
        reading?.isDangerousCell = contains {
            $0.isDangerousCell && $0.isCell(at: point, cellSize: Self.cellSize)
        }
        return reading
    }
}

/// Whether an actor is in water, as it was when the actor last lived with a loaded body.
nonisolated public struct ActorWaterMark: Equatable, Sendable {
    public var isWet: Bool
    /// The damage flag of its cell's water type then, for an actor whose cell is not loaded.
    public var isDangerousCell: Bool

    public init(isWet: Bool, isDangerousCell: Bool) {
        self.isWet = isWet
        self.isDangerousCell = isDangerousCell
    }
}
