// Grass placement: LAND texture shares pick LTEX-linked GRAS per 256-unit patch, with the
// game's per-texture limit and coverage threshold (docs/skyrim/world/grass.md). The random numbers
// are OpenSky's own; the game's generator is not matched.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import simd

/// One cell-owned grass instance before mesh loading/GPU batching.
nonisolated public struct GrassPlacement: Equatable, Sendable {
    public let grass: FormID
    public let modelPath: String
    public let position: SIMD3<Float>
    public let normal: SIMD3<Float>
    public let yawRadians: Float
    public let scale: SIMD3<Float>
    public let color: SIMD3<Float>
    public let wavePeriod: Float
    public let flags: Grass.Flags
}

/// The game's two grass settings, at their INI defaults.
nonisolated public struct GrassPlacementSettings: Equatable, Sendable {
    public var maximumTypesPerTexture: Int
    public var coverageThreshold: Float

    public init(maximumTypesPerTexture: Int = 2, coverageThreshold: Float = 0) {
        self.maximumTypesPerTexture = maximumTypesPerTexture
        self.coverageThreshold = coverageThreshold
    }

    /// The game reads one grass more than the setting names.
    var grassesPerTexture: Int {
        max(maximumTypesPerTexture, 0) + 1
    }

    var threshold: Float {
        guard coverageThreshold.isFinite, coverageThreshold > 0 else { return 0 }
        return coverageThreshold > 1 ? 0.9 : coverageThreshold
    }
}

nonisolated public enum GrassPlacementBuilder: Sendable {
    static let patchSize: Float = 256
    static let minimumSpacing: Float = 20
    static let maximumPatchEntries = 16
    static let layerGateByte: UInt8 = 25
    static let patchesPerQuadrantAxis = 8
    static let layerSlots = 6
    static let alphaSlots = 5

    struct Quadrant {
        var base: FormID?
        var slots = [FormID?](repeating: nil, count: layerSlots)
        var bytes = [[UInt8]](repeating: [], count: layerSlots)
    }

    struct Patch {
        let quadrant: Int
        let column: Int
        let row: Int

        /// The patch's south-west corner in cell-local units.
        var origin: SIMD2<Float> {
            let half = TerrainMeshBuilder.cellSize * 0.5
            let quadrantOrigin = SIMD2<Float>(
                quadrant & 1 == 0 ? 0 : half,
                quadrant & 2 == 0 ? 0 : half
            )
            return quadrantOrigin + SIMD2(Float(column), Float(row)) * patchSize
        }

        /// The nine quadrant vertices around the patch centre, south row first.
        var vertices: [Int] {
            let centre = SIMD2(column * 2 + 1, row * 2 + 1)
            return (-1 ... 1).flatMap { dy in
                (-1 ... 1).map { dx in
                    (centre.y + dy) * TerrainMeshBuilder.quadrantDimension + centre.x + dx
                }
            }
        }
    }

    struct Entry {
        let grass: Grass
        let data: Grass.PlacementData
        let modelPath: String
        let slot: Int
        let densities: [Float]
    }

    struct Ground {
        let land: Land
        let heightField: TerrainHeightField
        let waterHeight: Float?
    }

    struct Records {
        let landTextures: [UInt32: LandTexture]
        let grasses: [UInt32: Grass]
    }

    /// Pure placement pass: quadrants, then patches, then base and layer slots in order.
    public static func placements(
        land: Land,
        heightField: TerrainHeightField,
        landTextures: [UInt32: LandTexture],
        grasses: [UInt32: Grass],
        waterHeight: Float? = nil,
        settings: GrassPlacementSettings = GrassPlacementSettings()
    ) -> [GrassPlacement] {
        let quadrants = terrainQuadrants(land: land)
        let ground = Ground(land: land, heightField: heightField, waterHeight: waterHeight)
        let records = Records(landTextures: landTextures, grasses: grasses)
        var result: [GrassPlacement] = []
        for (index, quadrant) in quadrants.enumerated() {
            for row in 0 ..< patchesPerQuadrantAxis {
                for column in 0 ..< patchesPerQuadrantAxis {
                    let patch = Patch(quadrant: index, column: column, row: row)
                    let entries = patchEntries(
                        patch, quadrant: quadrant, records: records, settings: settings
                    )
                    for entry in entries {
                        result += placements(of: entry, in: patch, ground: ground)
                    }
                }
            }
        }
        return result
    }
}

// MARK: - Patch entries

nonisolated extension GrassPlacementBuilder {
    static func terrainQuadrants(land: Land) -> [Quadrant] {
        var result = [Quadrant](repeating: Quadrant(), count: 4)
        for base in land.baseTextures where base.quadrant < 4 {
            if result[Int(base.quadrant)].base == nil {
                result[Int(base.quadrant)].base = base.texture
            }
        }
        for layer in land.layers where layer.quadrant < 4 {
            let slot = min(max(Int(layer.layer), 0), layerSlots - 1)
            guard result[Int(layer.quadrant)].slots[slot] == nil else { continue }
            result[Int(layer.quadrant)].slots[slot] = layer.texture
            if slot < alphaSlots {
                var bytes = [UInt8](repeating: 0, count: TerrainMeshBuilder.quadrantVertexCount)
                for sample in layer.alphas where Int(sample.position) < bytes.count {
                    bytes[Int(sample.position)] = opacityByte(sample.opacity)
                }
                result[Int(layer.quadrant)].bytes[slot] = bytes
            }
        }
        return result
    }

    /// The game reads a share above 1 as a percentage.
    static func opacityByte(_ opacity: Float) -> UInt8 {
        guard opacity.isFinite else { return 0 }
        let share = opacity > 1 ? opacity * 0.01 : opacity
        return UInt8(min(max(share, 0), 1) * 255)
    }

    static func patchEntries(
        _ patch: Patch,
        quadrant: Quadrant,
        records: Records,
        settings: GrassPlacementSettings
    ) -> [Entry] {
        let vertices = patch.vertices
        let threshold = settings.threshold
        var entries: [Entry] = []
        func add(texture: FormID?, slot: Int, passes: [Bool]) {
            guard let texture, let textureRecord = records.landTextures[texture.rawValue]
            else { return }
            for grassID in textureRecord.grasses.prefix(settings.grassesPerTexture) {
                guard
                    entries.count < maximumPatchEntries,
                    let grass = records.grasses[grassID.rawValue],
                    let data = grass.placement,
                    let modelPath = grass.modelPath
                else { continue }
                let density = Float(data.density) * 0.01
                let densities = passes.map { $0 ? density : 0 }
                guard densities.reduce(0, +) / Float(densities.count) >= threshold else { continue }
                entries.append(Entry(
                    grass: grass, data: data, modelPath: modelPath,
                    slot: slot, densities: densities
                ))
            }
        }
        let layerSums = vertices.map { vertex in
            quadrant.bytes.prefix(alphaSlots).reduce(0) { sum, bytes in
                sum + (vertex < bytes.count ? Int(bytes[vertex]) : 0)
            }
        }
        add(texture: quadrant.base, slot: 0, passes: layerSums.map { sum in
            1 - Float(sum) / 255 > threshold
        })
        let byteThreshold = UInt8((threshold * 255).rounded(.down))
        for slot in 0 ..< layerSlots {
            let bytes = vertices.map { vertex in
                vertex < quadrant.bytes[slot].count ? quadrant.bytes[slot][vertex] : 0
            }
            guard bytes.contains(where: { $0 > layerGateByte }) else { continue }
            add(texture: quadrant.slots[slot], slot: slot + 1, passes: bytes.map {
                $0 > byteThreshold
            })
        }
        return entries
    }

    /// Bilinear blend of the nine vertex densities, at a patch-local position.
    static func density(_ densities: [Float], at local: SIMD2<Float>) -> Float {
        let grid = simd_clamp(local / TerrainMeshBuilder.quadSize, .zero, SIMD2(repeating: 2))
        let cell = simd_min(SIMD2<Int>(Int(grid.x), Int(grid.y)), SIMD2(repeating: 1))
        let fraction = grid - SIMD2(Float(cell.x), Float(cell.y))
        func value(_ dx: Int, _ dy: Int) -> Float {
            densities[(cell.y + dy) * 3 + cell.x + dx]
        }
        let south = value(0, 0) + (value(1, 0) - value(0, 0)) * fraction.x
        let north = value(0, 1) + (value(1, 1) - value(0, 1)) * fraction.x
        return south + (north - south) * fraction.y
    }
}

// MARK: - Candidates

nonisolated extension GrassPlacementBuilder {
    /// Points per patch side; a range of 0 or above the patch size gives none.
    static func candidatesPerAxis(positionRange: Float) -> Int {
        guard positionRange.isFinite, positionRange > 0 else { return 0 }
        return min(Int(patchSize / minimumSpacing), Int((patchSize / positionRange).rounded(.down)))
    }

    static func placements(of entry: Entry, in patch: Patch, ground: Ground) -> [GrassPlacement] {
        let data = entry.data
        guard
            data.heightRange.isFinite, data.colorRange.isFinite, data.wavePeriod.isFinite
        else { return [] }
        let minimumSlope = min(Float(data.minimumSlopeDegrees), 90)
        let maximumSlope = min(Float(data.maximumSlopeDegrees), 90)
        let count = candidatesPerAxis(positionRange: data.positionRange)
        guard minimumSlope <= maximumSlope, count > 0 else { return [] }
        let spacing = patchSize / Float(count)
        let cellOrigin = SIMD2<Float>(
            Float(ground.heightField.coordinate.x),
            Float(ground.heightField.coordinate.y)
        ) * TerrainMeshBuilder.cellSize
        var result: [GrassPlacement] = []
        for row in 0 ..< count {
            for column in 0 ..< count {
                var random = SplitMix64(seed: candidateSeed(
                    coordinate: ground.heightField.coordinate,
                    land: ground.land.formID,
                    grass: entry.grass.formID,
                    key: candidateKey(patch: patch, slot: entry.slot, column: column, row: row)
                ))
                let centre = (SIMD2(Float(column), Float(row)) + 0.5) * spacing
                let offset = SIMD2(random.unitFloat() - 0.5, random.unitFloat() - 0.5) * spacing
                let inPatch = simd_clamp(
                    centre + offset,
                    .zero,
                    SIMD2(repeating: patchSize.nextDown)
                )
                guard random.unitFloat() < density(entry.densities, at: inPatch) else { continue }
                let local = patch.origin + inPatch
                let worldXY = cellOrigin + local
                guard
                    let sample = ground.heightField.sample(at: worldXY), !sample.isHidden
                else { continue }
                let slope = slopeDegrees(normal: sample.normal)
                guard
                    slope >= minimumSlope, slope <= maximumSlope,
                    passesWaterRule(
                        height: sample.height,
                        waterHeight: ground.waterHeight,
                        data: data
                    )
                else { continue }
                result.append(instance(
                    of: entry,
                    on: (SIMD3(worldXY.x, worldXY.y, sample.height), sample.normal),
                    land: vertexColor(land: ground.land, at: local),
                    random: &random
                ))
            }
        }
        return result
    }

    private static func instance(
        of entry: Entry,
        on surface: (position: SIMD3<Float>, normal: SIMD3<Float>),
        land: SIMD3<Float>,
        random: inout SplitMix64
    ) -> GrassPlacement {
        let data = entry.data
        let scale = instanceScale(data: data, random: &random)
        let color = SIMD3(repeating: brightness(
            land: land, range: data.colorRange, random: &random
        ))
        return GrassPlacement(
            grass: entry.grass.formID,
            modelPath: entry.modelPath,
            position: surface.position,
            normal: surface.normal,
            yawRadians: random.unitFloat() * 2 * .pi,
            scale: scale,
            color: color,
            wavePeriod: data.wavePeriod,
            flags: data.flags
        )
    }

    private static func candidateKey(patch: Patch, slot: Int, column: Int, row: Int) -> UInt64 {
        let patchIndex = (patch.quadrant * patchesPerQuadrantAxis + patch.row)
            * patchesPerQuadrantAxis + patch.column
        return UInt64(patchIndex) << 24 | UInt64(slot) << 16 | UInt64(row) << 8 | UInt64(column)
    }

    private static func candidateSeed(
        coordinate: CellCoordinate, land: FormID, grass: FormID, key: UInt64
    ) -> UInt64 {
        let cell = UInt64(UInt32(bitPattern: coordinate.x)) << 32
            | UInt64(UInt32(bitPattern: coordinate.y))
        return cell
            ^ UInt64(land.rawValue) &* 0x9E37_79B9_7F4A_7C15
            ^ UInt64(grass.rawValue) &* 0xD1B5_4A32_D192_ED03
            ^ key &* 0x94D0_49BB_1331_11EB
    }
}

// MARK: - Terrain attributes + GRAS controls

nonisolated extension GrassPlacementBuilder {
    /// Triangle interpolation on the SW-NE diagonal, as the terrain mesh draws it.
    private static func vertexColor(land: Land, at local: SIMD2<Float>) -> SIMD3<Float> {
        guard let colors = land.colors, colors.count == Land.vertexCount else {
            return SIMD3(repeating: 1)
        }
        let dimension = Land.dimension
        let grid = simd_clamp(
            local / TerrainMeshBuilder.quadSize, .zero, SIMD2(repeating: Float(dimension - 1))
        )
        let column = min(Int(grid.x), dimension - 2)
        let row = min(Int(grid.y), dimension - 2)
        let fraction = simd_clamp(grid - SIMD2(Float(column), Float(row)), .zero, .one)
        func color(_ dx: Int, _ dy: Int) -> SIMD3<Float> {
            let value = colors[(row + dy) * dimension + column + dx]
            return SIMD3(Float(value.x), Float(value.y), Float(value.z)) / 255
        }
        if fraction.y <= fraction.x {
            return color(0, 0) * (1 - fraction.x) + color(1, 0) * (fraction.x - fraction.y)
                + color(1, 1) * fraction.y
        }
        return color(0, 0) * (1 - fraction.y) + color(1, 1) * fraction.x
            + color(0, 1) * (fraction.y - fraction.x)
    }

    private static func instanceScale(
        data: Grass.PlacementData,
        random: inout SplitMix64
    ) -> SIMD3<Float> {
        let variation = abs(data.heightRange)
        let heightScale = max(0.05, 1 + (random.unitFloat() * 2 - 1) * variation)
        if data.flags.contains(.uniformScaling) {
            return SIMD3(repeating: heightScale)
        }
        return SIMD3(1, 1, heightScale)
    }

    /// The game shades each grass instance by one grey value: the land colour's brightness,
    /// varied by the `GRAS` colour range (docs/skyrim/rendering/surface-shading.md#grass).
    static func brightness(
        land: SIMD3<Float>, range: Float, random: inout SplitMix64
    ) -> Float {
        let luminance = simd_dot(land, SIMD3(0.31, 0.37, 0.32))
        let spread = min(max(range, 0), 1)
        let variation = (1 - spread) + spread * (random.unitFloat() * 0.5 - 0.25)
        return min(max(luminance * variation, 0), 0.99)
    }

    private static func slopeDegrees(normal: SIMD3<Float>) -> Float {
        acos(min(max(normal.z, -1), 1)) * 180 / .pi
    }

    private static func passesWaterRule(
        height: Float,
        waterHeight: Float?,
        data: Grass.PlacementData
    ) -> Bool {
        guard let waterHeight, waterHeight.isFinite else { return true }
        let delta = height - waterHeight
        let distance = Float(data.unitsFromWater)
        return switch data.waterRule {
        case .aboveAtLeast: delta >= distance
        case .aboveAtMost: delta >= 0 && delta <= distance
        case .belowAtLeast: delta <= -distance
        case .belowAtMost: delta <= 0 && delta >= -distance
        case .eitherAtLeast: abs(delta) >= distance
        case .eitherAtMost: abs(delta) <= distance
        case .eitherAtMostAbove: delta <= 0 || delta <= distance
        case .eitherAtMostBelow: delta >= 0 || delta >= -distance
        case .unknown: true
        }
    }
}
