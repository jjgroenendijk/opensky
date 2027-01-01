// Which object LOD shapes take the projected snow and ash materials
// (docs/skyrim/rendering/lod-shading.md#projected-lod-snow).

import Foundation
@testable import OpenSkyCells
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import Testing

struct LODMaterialShapeTests {
    private typealias Builder = CellSceneBuilder.CellDistantLODBuilder

    @Test func shapeNamesMatchExactlyWithOrWithoutLargeRef() {
        let projection = ModelSurfaceOverride.ShapeProjection(
            name: "objsnowHD", projected: ProjectedMaterial(
                diffuseTexture: nil, noiseTexture: nil, direction: SIMD3(0, 0, 1), maxAngle: 87,
                falloffScale: 1, falloffBias: 0, noiseUVScale: 1, materialUVScale: 1,
                singlePassColor: SIMD3(1, 1, 1), singlePass: true, isSnow: false
            )
        )
        #expect(projection.matches("objsnowhd"))
        #expect(projection.matches("objsnowhd-largeref"))
        #expect(!projection.matches("objsnowhd2"))
        #expect(!projection.matches("objsnow"))
    }

    @Test func ashShapesTakeTheAshDefaultObjects() {
        let shapes = Builder.lodMaterialShapes([
            "SLDM": FormID(1), "SLHD": FormID(2), "ALDM": FormID(3), "ALHD": FormID(4)
        ])
        #expect(shapes.map(\.name) == ["objsnow", "objsnowHD", "objash", "objashHD"])
        #expect(shapes.map(\.material) == [FormID(1), FormID(2), FormID(3), FormID(4)])
        #expect(shapes.map(\.threshold) == [100, 87, 100, 87])
    }

    @Test func withoutBothAshMaterialsAshShapesTakeSnow() {
        let shapes = Builder.lodMaterialShapes([
            "SLDM": FormID(1), "SLHD": FormID(2), "ALDM": FormID(3)
        ])
        #expect(shapes.map(\.material) == [FormID(1), FormID(2), FormID(1), FormID(2)])
    }

    @Test func lodSnowSpreadsTheFalloffOverTheOpenThresholdAndKeepsTheColour() {
        let properties = MaterialObject.Properties(
            falloffScale: 2, falloffBias: 0.5, noiseUVScale: 3, materialUVScale: 4,
            projectionVector: SIMD3(0, 0, 1), normalDampener: nil,
            singlePassColor: SIMD3(0.5, 0.6, 0.7), isSinglePass: true, isSnow: true, size: 44
        )
        let material = Builder.lodSnow(properties, threshold: 90)
        #expect(material.maxAngle == 90)
        #expect(abs(material.falloffScale - 2) < 0.0001)
        #expect(material.falloffBias == 0)
        #expect(material.noiseUVScale == 3)
        #expect(material.singlePassColor == SIMD3(0.5, 0.6, 0.7))
        #expect(!material.isSnow)
    }
}
