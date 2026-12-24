// The bounding sphere of a whole model, merged node by node from the shapes' own spheres.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct NIFModelSphereTests {
    private static func shape(centre: SIMD3<Float>, radius: Float, flags: UInt32 = 0xE) -> Data {
        NIFFixture.bsTriShape(
            prefix: NIFFixture.avObjectPrefix(flags: flags), center: centre, radius: radius,
            attributes: 0x1B, strideDwords: 7
        )
    }

    /// Two spheres of radius 1 at x 0 and 6, the second through a moved node: one of radius 4
    /// around x 3 holds both. A hidden shape counts, and one with radius 0 does not.
    @Test func aNodesSphereHoldsItsChildren() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1, 2, 4, -1])),
            .init("BSTriShape", Self.shape(centre: .zero, radius: 1)),
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(translation: SIMD3(4, 0, 0)), children: [3]
            )),
            .init("BSTriShape", Self.shape(centre: SIMD3(2, 0, 0), radius: 1, flags: 0xF)),
            .init("BSTriShape", Self.shape(centre: SIMD3(0, 900, 0), radius: 0))
        ]))
        let sphere = try #require(try file.boundedModel().sphere)
        #expect(simd_distance(sphere.center, SIMD3(3, 0, 0)) < 1e-5)
        #expect(abs(sphere.radius - 4) < 1e-5)
    }

    @Test func aFileWithoutShapesHasNoSphere() throws {
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode())
        ]))
        let bounded = try file.boundedModel()
        #expect(bounded.sphere == nil)
        #expect(bounded.model.meshes.isEmpty)
    }
}
