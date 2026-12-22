// CPU-side terrain collision surface for walk mode (milestone 4.1). LAND's
// 33x33 heights use the exact SW->NE quad split emitted by
// TerrainMeshBuilder, so sampled height + face normal match rendered planes.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import simd

/// What hides the land from view. Hidden land still collides
/// (docs/skyrim/physics/collision-world.md#land).
nonisolated public enum TerrainVisibility: Equatable, Sendable {
    case shown
    case hiddenQuadrant
    /// The worldspace has the "no landscape" flag.
    case hiddenWorld
}

/// One point on the land in world space.
nonisolated public struct TerrainGroundSample: Equatable, Sendable {
    /// What a land height lookup answers in a "no landscape" world.
    static let noLandscapeHeight: Float = -2048

    public let height: Float
    public let normal: SIMD3<Float>
    /// The MATT material of the ground here: the heaviest-painted texture at the nearest
    /// vertex. Nil without LAND or when the LTEX names no MATT.
    public let material: FormID?
    public let visibility: TerrainVisibility

    public init(
        height: Float, normal: SIMD3<Float>, material: FormID? = nil,
        visibility: TerrainVisibility = .shown
    ) {
        self.height = height
        self.normal = normal
        self.material = material
        self.visibility = visibility
    }

    public var isHidden: Bool {
        visibility != .shown
    }

    /// The land height for a rule that looks it up and does not collide with it.
    public var lookupHeight: Float {
        visibility == .hiddenWorld ? Self.noLandscapeHeight : height
    }

    /// Whether the land is above `height` in a "no landscape" world, where nothing is lifted
    /// onto it. In any other world the land lifts a body below it that nothing holds, in a
    /// hidden quadrant too (docs/skyrim/ai/navigation.md#the-height-of-the-ground).
    public func isCeiling(over height: Float) -> Bool {
        visibility == .hiddenWorld && self.height > height
    }
}

/// One 128-unit terrain quad in world space. The corners run south-west, south-east,
/// north-east, north-west, counterclockwise seen from above; the quad splits along
/// south-west to north-east, as `TerrainHeightField.sample(at:)` does.
nonisolated public struct TerrainQuad: Equatable, Sendable {
    public let corners: [SIMD3<Float>]
    /// The ground material at the quad's centre.
    public let material: FormID?
}

/// Immutable height field retained beside one streamed exterior CellScene.
/// Cell load/unload therefore controls render + collision lifetime together.
nonisolated public struct TerrainHeightField: Equatable, Sendable {
    public let coordinate: CellCoordinate
    public let heights: [Float]
    public let hiddenQuadrants: UInt32
    /// Per-vertex ground material, or nil when the cell resolved none.
    public let surfaceMaterials: TerrainSurfaceMaterials?
    /// False in a "no landscape" world, whose land only collides.
    public let hasLandscape: Bool

    public init?(
        coordinate: CellCoordinate,
        heights: [Float],
        hiddenQuadrants: UInt32 = 0,
        surfaceMaterials: TerrainSurfaceMaterials? = nil,
        hasLandscape: Bool = true
    ) {
        guard heights.count == Land.vertexCount else { return nil }
        self.coordinate = coordinate
        self.heights = heights
        self.hiddenQuadrants = hiddenQuadrants
        self.surfaceMaterials = surfaceMaterials
        self.hasLandscape = hasLandscape
    }

    /// The box around the cell's land.
    public var bounds: ModelBounds {
        let low = SIMD2(Float(coordinate.x), Float(coordinate.y)) * TerrainMeshBuilder.cellSize
        let high = low + TerrainMeshBuilder.cellSize
        return ModelBounds(
            min: SIMD3(low, heights.min() ?? 0), max: SIMD3(high, heights.max() ?? 0)
        )
    }

    /// Samples a world XY point. Each 128-unit quad is split SW->NE exactly
    /// like TerrainMeshBuilder.gridMesh: south triangle SW/SE/NE, north
    /// triangle SW/NE/NW. Barycentric interpolation stays on those planes;
    /// it is intentionally not bilinear.
    public func sample(at worldPosition: SIMD2<Float>) -> TerrainGroundSample? {
        let origin = SIMD2<Float>(
            Float(coordinate.x) * TerrainMeshBuilder.cellSize,
            Float(coordinate.y) * TerrainMeshBuilder.cellSize
        )
        let local = worldPosition - origin
        guard
            local.x >= 0, local.y >= 0,
            local.x <= TerrainMeshBuilder.cellSize,
            local.y <= TerrainMeshBuilder.cellSize
        else { return nil }

        let gridMaximum = TerrainMeshBuilder.gridDimension - 2
        let scaledX = local.x / TerrainMeshBuilder.quadSize
        let scaledY = local.y / TerrainMeshBuilder.quadSize
        let column = min(Int(scaledX.rounded(.down)), gridMaximum)
        let row = min(Int(scaledY.rounded(.down)), gridMaximum)
        let visibility = visibility(column: column, row: row)
        let fractionX = min(max(scaledX - Float(column), 0), 1)
        let fractionY = min(max(scaledY - Float(row), 0), 1)
        let southWest = height(column: column, row: row)
        let southEast = height(column: column + 1, row: row)
        let northWest = height(column: column, row: row + 1)
        let northEast = height(column: column + 1, row: row + 1)

        // The material is per vertex while the height is interpolated across
        // the face, so it snaps to the nearest corner of the quad rather than
        // blending: a surface is one material or the other, never half of each.
        let material = surfaceMaterials?.material(
            column: column + (fractionX >= 0.5 ? 1 : 0),
            row: row + (fractionY >= 0.5 ? 1 : 0)
        )
        if fractionY <= fractionX {
            let height = southWest * (1 - fractionX)
                + southEast * (fractionX - fractionY)
                + northEast * fractionY
            return TerrainGroundSample(
                height: height,
                normal: faceNormal(
                    southWest: southWest,
                    eastOrNorthEast: southEast,
                    northOrNorthEast: northEast,
                    secondAxisIsNorth: false
                ),
                material: material, visibility: visibility
            )
        }
        let height = southWest * (1 - fractionY)
            + northEast * fractionX
            + northWest * (fractionY - fractionX)
        return TerrainGroundSample(
            height: height,
            normal: faceNormal(
                southWest: southWest,
                eastOrNorthEast: northEast,
                northOrNorthEast: northWest,
                secondAxisIsNorth: true
            ),
            material: material, visibility: visibility
        )
    }

    /// What a land height lookup answers at a world XY point, also in a quad the cell hides.
    public func landHeight(at worldPosition: SIMD2<Float>) -> Float? {
        sample(at: worldPosition)?.lookupHeight
    }

    /// The quads under a world XY box, edges included. A box partly outside the cell
    /// gets the quads inside it; a box wholly outside gets none.
    public func quads(from lower: SIMD2<Float>, to upper: SIMD2<Float>) -> [TerrainQuad] {
        let size = TerrainMeshBuilder.quadSize
        let origin = SIMD2<Float>(Float(coordinate.x), Float(coordinate.y))
            * TerrainMeshBuilder.cellSize
        let last = Float(TerrainMeshBuilder.gridDimension - 2)
        let low = (lower - origin) / size
        let high = (upper - origin) / size
        guard
            all(low .<= high), all(high .>= 0), all(low .<= SIMD2(repeating: last + 1))
        else { return [] }
        let first = simd_clamp(low.rounded(.down), .zero, SIMD2(repeating: last))
        let end = simd_clamp(high.rounded(.down), .zero, SIMD2(repeating: last))
        var quads: [TerrainQuad] = []
        for row in Int(first.y) ... Int(end.y) {
            for column in Int(first.x) ... Int(end.x) {
                quads.append(quad(column: column, row: row, origin: origin))
            }
        }
        return quads
    }

    private func quad(column: Int, row: Int, origin: SIMD2<Float>) -> TerrainQuad {
        let size = TerrainMeshBuilder.quadSize
        func corner(_ east: Int, _ north: Int) -> SIMD3<Float> {
            SIMD3(
                origin.x + Float(column + east) * size,
                origin.y + Float(row + north) * size,
                height(column: column + east, row: row + north)
            )
        }
        let centre = origin + (SIMD2(Float(column), Float(row)) + 0.5) * size
        return TerrainQuad(
            corners: [corner(0, 0), corner(1, 0), corner(1, 1), corner(0, 1)],
            material: sample(at: centre)?.material
        )
    }

    private func height(column: Int, row: Int) -> Float {
        heights[row * TerrainMeshBuilder.gridDimension + column]
    }

    private func visibility(column: Int, row: Int) -> TerrainVisibility {
        guard hasLandscape else { return .hiddenWorld }
        let east = column >= (TerrainMeshBuilder.gridDimension - 1) / 2
        let north = row >= (TerrainMeshBuilder.gridDimension - 1) / 2
        let quadrant = (north ? 2 : 0) + (east ? 1 : 0)
        return hiddenQuadrants & (1 << UInt32(quadrant)) != 0 ? .hiddenQuadrant : .shown
    }

    /// Normal from same CCW vertex order as rendered indices. Parameters are
    /// named around triangle role to keep both triangle branches explicit.
    private func faceNormal(
        southWest: Float,
        eastOrNorthEast: Float,
        northOrNorthEast: Float,
        secondAxisIsNorth: Bool
    ) -> SIMD3<Float> {
        let size = TerrainMeshBuilder.quadSize
        let first = secondAxisIsNorth
            ? SIMD3<Float>(size, size, eastOrNorthEast - southWest)
            : SIMD3<Float>(size, 0, eastOrNorthEast - southWest)
        let second = secondAxisIsNorth
            ? SIMD3<Float>(0, size, northOrNorthEast - southWest)
            : SIMD3<Float>(size, size, northOrNorthEast - southWest)
        return simd_normalize(simd_cross(first, second))
    }
}
