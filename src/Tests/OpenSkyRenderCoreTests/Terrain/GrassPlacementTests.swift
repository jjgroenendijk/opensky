// Pure procedural grass placement tests over synthetic LAND/LTEX/GRAS
// records. Covers deterministic seeding, texture shares, the type limit, terrain limits, and
// GRAS variance controls without game assets.

import Foundation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyRenderCore
import simd
import Testing

struct GrassPlacementTests {
    /// A 64-unit range gives 4 x 4 points per 256-unit patch, 64 patches per quarter.
    private static let fullCellCount = 4096

    @Test func fullCoverageProducesDeterministicVariedPlacements() throws {
        let grassID: UInt32 = 0x200
        let textureID: UInt32 = 0x100
        let land = try makeLand(baseTexture: textureID, vertexColor: SIMD3(128, 96, 64))
        let grass = try makeGrass(
            formID: grassID,
            positionRange: 64,
            heightRange: 0.5,
            colorRange: 0.5,
            flags: 0x02
        )
        let heights = try #require(land.heightField?.heights)
        let field = try #require(TerrainHeightField(
            coordinate: CellCoordinate(x: 6, y: -2),
            heights: heights
        ))
        let textures = try [textureID: makeLandTexture(
            formID: textureID,
            grasses: [grassID]
        )]
        let grasses = [grassID: grass]

        let first = GrassPlacementBuilder.placements(
            land: land,
            heightField: field,
            landTextures: textures,
            grasses: grasses
        )
        let second = GrassPlacementBuilder.placements(
            land: land,
            heightField: field,
            landTextures: textures,
            grasses: grasses
        )

        #expect(first == second)
        #expect(first.count == Self.fullCellCount)
        #expect(first.allSatisfy { $0.position.z == 40 })
        #expect(first.allSatisfy { $0.normal == SIMD3(0, 0, 1) })
        #expect(first.allSatisfy { $0.scale.x == $0.scale.z && $0.scale.y == $0.scale.z })
        #expect(first.allSatisfy { (0.5 ... 1.5).contains($0.scale.z) })
        #expect(first.contains { $0.scale.z != 1 })
        // Brightness 95.68 / 255 times (0.5 + 0.5 u), u in [-0.25, 0.25), as one grey value.
        #expect(first.allSatisfy { $0.color.x == $0.color.y && $0.color.y == $0.color.z })
        #expect(first.allSatisfy { (0.140 ..< 0.235).contains($0.color.x) })
        #expect(Set(first.map(\.color.x)).count > 1)
        #expect(first.contains { placement in
            let localX = placement.position.x - Float(field.coordinate.x) * 4096
            return abs(localX.truncatingRemainder(dividingBy: 64) - 32) > 1
        })
    }

    @Test func neighboringCellUsesDifferentSeed() throws {
        let fixture = try fullCoverageFixture()
        let heights = try #require(fixture.land.heightField?.heights)
        let firstField = try #require(TerrainHeightField(
            coordinate: CellCoordinate(x: 0, y: 0),
            heights: heights
        ))
        let nextField = try #require(TerrainHeightField(
            coordinate: CellCoordinate(x: 1, y: 0),
            heights: heights
        ))
        let first = GrassPlacementBuilder.placements(
            land: fixture.land,
            heightField: firstField,
            landTextures: fixture.textures,
            grasses: fixture.grasses
        )
        let next = GrassPlacementBuilder.placements(
            land: fixture.land,
            heightField: nextField,
            landTextures: fixture.textures,
            grasses: fixture.grasses
        )
        let firstLocal = first.map { SIMD2($0.position.x, $0.position.y) }
        let nextLocal = next.map { SIMD2($0.position.x - 4096, $0.position.y) }
        #expect(firstLocal != nextLocal)
    }

    @Test(arguments: [Float(1), 100])
    func paintedLayerReplacesTheBaseTexturesGrass(opacity: Float) throws {
        // The base share is 1 - 255 / 255 = 0 under the layer, at the threshold.
        let placements = try paintedPlacements(opacity: opacity)
        let painted = placements.filter { $0.position.x < 2048 && $0.position.y < 2048 }
        #expect(placements.count == Self.fullCellCount)
        #expect(painted.count == Self.fullCellCount / 4)
        #expect(painted.allSatisfy { $0.grass.rawValue == 0x201 })
        #expect(placements.filter { $0.grass.rawValue == 0x201 }.count == painted.count)
    }

    @Test func layerAtOrBelowTheGateGivesTheBaseTexturesGrass() throws {
        // 0.09 x 255 = 22, at most 25 everywhere: the layer gives no grass.
        let placements = try paintedPlacements(opacity: 0.09)
        #expect(placements.count == Self.fullCellCount)
        #expect(placements.allSatisfy { $0.grass.rawValue == 0x200 })
    }

    @Test func aTextureGivesOneGrassMoreThanTheTypeLimit() throws {
        let textureID: UInt32 = 0x100
        let grassIDs: [UInt32] = [0x200, 0x201, 0x202, 0x203]
        let land = try makeLand(baseTexture: textureID)
        let heights = try #require(land.heightField?.heights)
        let field = try #require(TerrainHeightField(
            coordinate: CellCoordinate(x: 0, y: 0),
            heights: heights
        ))
        let grasses = try Dictionary(uniqueKeysWithValues: grassIDs.map {
            try ($0, makeGrass(formID: $0, positionRange: 128))
        })
        let placements = try GrassPlacementBuilder.placements(
            land: land,
            heightField: field,
            landTextures: [textureID: makeLandTexture(formID: textureID, grasses: grassIDs)],
            grasses: grasses
        )
        #expect(Set(placements.map(\.grass.rawValue)) == [0x200, 0x201, 0x202])
    }

    @Test func coverageThresholdFollowsTheGamesClamp() {
        #expect(GrassPlacementSettings(coverageThreshold: -1).threshold == 0)
        #expect(GrassPlacementSettings(coverageThreshold: 0.4).threshold == 0.4)
        #expect(GrassPlacementSettings(coverageThreshold: 3).threshold == 0.9)
        #expect(GrassPlacementSettings(maximumTypesPerTexture: 2).grassesPerTexture == 3)
    }

    @Test func candidateCountFollowsThePositionRange() {
        #expect(GrassPlacementBuilder.candidatesPerAxis(positionRange: 0) == 0)
        #expect(GrassPlacementBuilder.candidatesPerAxis(positionRange: 300) == 0)
        #expect(GrassPlacementBuilder.candidatesPerAxis(positionRange: 256) == 1)
        #expect(GrassPlacementBuilder.candidatesPerAxis(positionRange: 64) == 4)
        #expect(GrassPlacementBuilder.candidatesPerAxis(positionRange: 5) == 12)
    }

    @Test func densityBlendsTheNineVertices() {
        let densities: [Float] = [0, 0, 0, 0, 1, 0, 0, 0, 0]
        #expect(GrassPlacementBuilder.density(densities, at: SIMD2(128, 128)) == 1)
        #expect(GrassPlacementBuilder.density(densities, at: SIMD2(64, 128)) == 0.5)
        #expect(GrassPlacementBuilder.density(densities, at: SIMD2(64, 64)) == 0.25)
        #expect(GrassPlacementBuilder.density(densities, at: .zero) == 0)
    }

    @Test func densitySlopeWaterAndHiddenQuadrantsFilter() throws {
        let fixture = try fullCoverageFixture()
        let heights = try #require(fixture.land.heightField?.heights)
        let flat = try #require(TerrainHeightField(
            coordinate: CellCoordinate(x: 0, y: 0),
            heights: heights
        ))
        let zeroDensity = try makeGrass(formID: 0x200, density: 0, positionRange: 64)
        #expect(GrassPlacementBuilder.placements(
            land: fixture.land,
            heightField: flat,
            landTextures: fixture.textures,
            grasses: [0x200: zeroDensity]
        ).isEmpty)

        let steepOnly = try makeGrass(
            formID: 0x200,
            minimumSlope: 30,
            maximumSlope: 90,
            positionRange: 64
        )
        #expect(GrassPlacementBuilder.placements(
            land: fixture.land,
            heightField: flat,
            landTextures: fixture.textures,
            grasses: [0x200: steepOnly]
        ).isEmpty)

        let waterLimited = try makeGrass(
            formID: 0x200,
            unitsFromWater: 100,
            waterRule: 0,
            positionRange: 64
        )
        #expect(GrassPlacementBuilder.placements(
            land: fixture.land,
            heightField: flat,
            landTextures: fixture.textures,
            grasses: [0x200: waterLimited],
            waterHeight: 0
        ).isEmpty)

        let hidden = try #require(TerrainHeightField(
            coordinate: CellCoordinate(x: 0, y: 0),
            heights: heights,
            hiddenQuadrants: 0x01
        ))
        let visible = GrassPlacementBuilder.placements(
            land: fixture.land,
            heightField: hidden,
            landTextures: fixture.textures,
            grasses: fixture.grasses
        )
        #expect(visible.count == Self.fullCellCount * 3 / 4)
        #expect(visible.allSatisfy { !($0.position.x < 2048 && $0.position.y < 2048) })
    }
}

extension GrassPlacementTests {
    private struct Fixture {
        let land: Land
        let textures: [UInt32: LandTexture]
        let grasses: [UInt32: Grass]
    }

    private func fullCoverageFixture() throws -> Fixture {
        let textureID: UInt32 = 0x100
        let grassID: UInt32 = 0x200
        return try Fixture(
            land: makeLand(baseTexture: textureID),
            textures: [textureID: makeLandTexture(
                formID: textureID,
                grasses: [grassID]
            )],
            grasses: [grassID: makeGrass(formID: grassID, positionRange: 64)]
        )
    }

    /// Base texture 0x100 grows 0x200; layer 1 in the south-west quarter grows 0x201.
    private func paintedPlacements(opacity: Float) throws -> [GrassPlacement] {
        let land = try makeLand(
            baseTexture: 0x100,
            paintedTexture: 0x101,
            paintedQuadrant: 0,
            paintedOpacity: opacity
        )
        let heights = try #require(land.heightField?.heights)
        let field = try #require(TerrainHeightField(
            coordinate: CellCoordinate(x: 0, y: 0),
            heights: heights
        ))
        return try GrassPlacementBuilder.placements(
            land: land,
            heightField: field,
            landTextures: [
                0x100: makeLandTexture(formID: 0x100, grasses: [0x200]),
                0x101: makeLandTexture(formID: 0x101, grasses: [0x201])
            ],
            grasses: [
                0x200: makeGrass(formID: 0x200, positionRange: 64),
                0x201: makeGrass(formID: 0x201, positionRange: 64)
            ]
        )
    }

    private func makeLand(
        baseTexture: UInt32,
        paintedTexture: UInt32? = nil,
        paintedQuadrant: UInt8 = 0,
        paintedOpacity: Float = 0,
        vertexColor: SIMD3<UInt8>? = nil
    ) throws -> Land {
        var vhgt = Data()
        vhgt.appendFloat32(5)
        vhgt.append(contentsOf: [UInt8](repeating: 0, count: Land.vertexCount))
        vhgt.append(contentsOf: [0, 0, 0])
        var fields = ESMFixture.field("VHGT", vhgt)
        if let vertexColor {
            var colors = Data()
            for _ in 0 ..< Land.vertexCount {
                colors.append(vertexColor.x)
                colors.append(vertexColor.y)
                colors.append(vertexColor.z)
            }
            fields += ESMFixture.field("VCLR", colors)
        }
        for quadrant in UInt8(0) ... 3 {
            fields += ESMFixture.field(
                "BTXT",
                textureHeader(texture: baseTexture, quadrant: quadrant, layer: 0)
            )
        }
        if let paintedTexture {
            fields += ESMFixture.field(
                "ATXT",
                textureHeader(
                    texture: paintedTexture,
                    quadrant: paintedQuadrant,
                    layer: 1
                )
            )
            var opacity = Data()
            for position in UInt16(0) ..< UInt16(289) {
                opacity.appendUInt16(position)
                opacity.appendUInt16(0)
                opacity.appendFloat32(paintedOpacity)
            }
            fields += ESMFixture.field("VTXT", opacity)
        }
        return try Land(record: ESMFixture.parseRecord(ESMFixture.record(
            "LAND",
            formID: 0x300,
            data: fields
        )))
    }

    private func makeLandTexture(
        formID: UInt32,
        grasses: [UInt32]
    ) throws -> LandTexture {
        var fields = Data()
        for grass in grasses {
            var gnam = Data()
            gnam.appendUInt32(grass)
            fields += ESMFixture.field("GNAM", gnam)
        }
        return try LandTexture(record: ESMFixture.parseRecord(
            ESMFixture.record("LTEX", formID: formID, data: fields)
        ))
    }

    private func makeGrass(
        formID: UInt32,
        density: UInt8 = 100,
        minimumSlope: UInt8 = 0,
        maximumSlope: UInt8 = 90,
        unitsFromWater: UInt16 = 0,
        waterRule: UInt32 = 0,
        positionRange: Float,
        heightRange: Float = 0,
        colorRange: Float = 0,
        flags: UInt8 = 0
    ) throws -> Grass {
        var data = Data()
        data.append(density)
        data.append(minimumSlope)
        data.append(maximumSlope)
        data.append(0)
        data.appendUInt16(unitsFromWater)
        data.appendUInt16(0)
        data.appendUInt32(waterRule)
        data.appendFloat32(positionRange)
        data.appendFloat32(heightRange)
        data.appendFloat32(colorRange)
        data.appendFloat32(1)
        data.append(flags)
        data.append(contentsOf: [0, 0, 0])
        let fields = ESMFixture.field("MODL", ESMFixture.zstring("grass.nif"))
            + ESMFixture.field("DATA", data)
        return try Grass(record: ESMFixture.parseRecord(
            ESMFixture.record("GRAS", formID: formID, data: fields)
        ))
    }

    private func textureHeader(texture: UInt32, quadrant: UInt8, layer: Int16) -> Data {
        var data = Data()
        data.appendUInt32(texture)
        data.append(quadrant)
        data.append(0)
        data.appendUInt16(UInt16(bitPattern: layer))
        return data
    }
}
