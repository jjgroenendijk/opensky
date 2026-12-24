// Pure samplers behind particle draw order and mesh emitters.

import Foundation
@testable import OpenSkyFormatsMesh
@testable import OpenSkyRenderCore
import simd
import Testing

struct LivingEnvironmentSamplingTests {
    @Test func backToFrontPutsFarFirstAndKeepsTies() {
        let points: [SIMD3<Float>] = [SIMD3(1, 0, 0), SIMD3(5, 0, 0), SIMD3(-1, 0, 0)]
        let ordered = ParticleDrawOrder.backToFront(points, viewer: .zero) { $0 }
        #expect(ordered == [SIMD3(5, 0, 0), SIMD3(1, 0, 0), SIMD3(-1, 0, 0)])
    }

    @Test func meshSamplerUsesFaceCentreAndFaceNormal() {
        let source = MeshEmitterSource(
            meshRefs: [], velocity: .normals, emitFrom: .faceCenter, emissionAxis: .zero,
            positions: [SIMD3(0, 0, 0), SIMD3(3, 0, 0), SIMD3(0, 3, 0)],
            triangles: [SIMD3(0, 1, 2)]
        )
        let point = MeshEmitterSampler(source: source).sample { 0 }
        #expect(simd_distance(point.position, SIMD3(1, 1, 0)) < 1e-5)
        #expect(point.normal == SIMD3(0, 0, 1))
    }

    @Test func meshSamplerWithoutGeometryUsesOrigin() {
        let source = MeshEmitterSource(
            meshRefs: [], velocity: .random, emitFrom: .faceSurface, emissionAxis: .zero
        )
        #expect(MeshEmitterSampler(source: source).sample { 0.5 }.position == .zero)
    }
}
