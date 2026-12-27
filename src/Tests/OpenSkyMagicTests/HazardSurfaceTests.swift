// How a hazard turns to its surface (docs/skyrim/magic/hazard-looks.md#the-rotation), and
// what its record shows.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicInterface
import simd
import Testing

struct HazardSurfaceTests {
    private static func close(_ one: SIMD3<Float>, _ two: SIMD3<Float>) -> Bool {
        simd_distance(one, two) < 1e-5
    }

    @Test func aFloorTurnsTheModelAQuarter() throws {
        let turn = try #require(HazardSurface(normal: SIMD3(0, 0, 2)).rotation)
        #expect(Self.close(turn.columns.0, SIMD3(0, 1, 0)))
        #expect(Self.close(turn.columns.1, SIMD3(-1, 0, 0)))
        #expect(Self.close(turn.columns.2, SIMD3(0, 0, 1)))
    }

    /// Each part of the normal can be the smallest one.
    @Test(arguments: [SIMD3<Float>(0.1, 0.5, 0.8), SIMD3(0.5, 0.1, 0.8), SIMD3(0.8, 0.5, -0.1)])
    func anyNormalGivesARightHandedTurn(normal: SIMD3<Float>) throws {
        let turn = try #require(HazardSurface(normal: normal).rotation)
        #expect(Self.close(turn.columns.2, simd_normalize(normal)))
        #expect(abs(turn.determinant - 1) < 1e-4)
        let size = simd_abs(normal)
        let smallest = [size.x, size.y, size.z].firstIndex(of: size.min()) ?? 0
        #expect(abs(turn.columns.0[smallest]) < 1e-5 || abs(turn.columns.1[smallest]) < 1e-5)
    }

    @Test func aPathTurnsTheModelAlongItself() throws {
        let slope = HazardSurface(normal: SIMD3(0, -1, 1), path: SIMD3(0, 1, 0))
        let turn = try #require(slope.rotation)
        #expect(Self.close(turn.columns.1, simd_normalize(SIMD3(0, 1, 1))))
        #expect(Self.close(turn.columns.0, SIMD3(1, 0, 0)) || turn.determinant > 0)
        let along = HazardSurface(normal: SIMD3(0, 0, 1), path: SIMD3(0, 0, 5))
        #expect(along.rotation == HazardSurface(normal: SIMD3(0, 0, 1)).rotation)
    }

    @Test func aNormalWithoutALengthTurnsNothing() {
        #expect(HazardSurface(normal: .zero).rotation == nil)
    }

    @Test func theRecordGivesTheLookAndTheAlignFlag() throws {
        let data = ESMFixture.u32(0) + ESMFixture.f32(1, 2, 3, 4)
            + ESMFixture.u32(0x04, 0, 0x901, 0, 0x902)
        let hazard = ESMFixture.recordBytes("HAZD", formID: 0x10, fields: [
            ("MODL", ESMFixture.zstring("fire.nif")), ("DATA", data)
        ])
        let store = try HazardStore(plugins: [("base.esm", ESMFixture.plugin(records: [hazard]))])
        let key = ReferenceKey.plugin(name: "base.esm", objectID: 0x10)
        #expect(store.spec(for: key)?.alignsToSurface == true)
        #expect(store.look(for: key) == HazardLook(
            model: "fire.nif", light: .plugin(name: "base.esm", objectID: 0x901),
            sound: .plugin(name: "base.esm", objectID: 0x902)
        ))
        #expect(store.look(for: .generated(1)) == nil)
    }
}
