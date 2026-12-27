// Pure samplers behind particle draw order and mesh emitters.

import Foundation
@testable import OpenSkyFormatsMesh
@testable import OpenSkyRenderCore
import simd
import Testing

struct LivingEnvironmentSamplingTests {
    private static let triangle = MeshEmitterSource.Part(
        positions: [SIMD3(0, 0, 0), SIMD3(3, 0, 0), SIMD3(0, 3, 0)], triangles: [SIMD3(0, 1, 2)]
    )

    @Test func backToFrontPutsFarFirstAndKeepsTies() {
        let points: [SIMD3<Float>] = [SIMD3(1, 0, 0), SIMD3(5, 0, 0), SIMD3(-1, 0, 0)]
        let ordered = ParticleDrawOrder.backToFront(points, viewer: .zero) { $0 }
        #expect(ordered == [SIMD3(5, 0, 0), SIMD3(1, 0, 0), SIMD3(-1, 0, 0)])
    }

    @Test func meshSamplerUsesFaceCentreAndFaceNormal() {
        let source = MeshEmitterSource(
            meshRefs: [], velocity: .normals, emitFrom: .faceCenter, emissionAxis: .zero,
            parts: [Self.triangle]
        )
        let point = MeshEmitterSampler(source: source).sample { 0 }
        #expect(simd_distance(point.position, SIMD3(1, 1, 0)) < 1e-5)
        #expect(point.normal == SIMD3(0, 0, 1))
    }

    /// The game's fault: a point on the surface lies on the edge of the last two corners. The
    /// normal is the plain mean of the three stored ones.
    @Test func meshSamplerPutsSurfacePointsOnOneEdge() throws {
        var part = Self.triangle
        part.normals = [SIMD3(0, 0, 1), SIMD3(0, 0, 1), SIMD3(0, 1, 0)]
        let source = MeshEmitterSource(
            meshRefs: [], velocity: .normals, emitFrom: .faceSurface, emissionAxis: .zero,
            parts: [part]
        )
        let point = MeshEmitterSampler(source: source).sample { 0.25 }
        // 0.25 x the root of 0.25 of the way from the second to the third corner.
        #expect(simd_distance(point.position, SIMD3(3 - 0.375, 0.375, 0)) < 1e-5)
        let normal = try #require(point.normal)
        #expect(simd_distance(normal, simd_normalize(SIMD3(0, 1, 2))) < 1e-5)
        #expect(point.part == part)
    }

    @Test func meshSamplerPicksTheShapesEvenly() {
        var far = Self.triangle
        far.positions = far.positions.map { $0 + SIMD3(0, 0, 50) }
        far.triangles = Array(repeating: SIMD3(0, 1, 2), count: 9)
        let sampler = MeshEmitterSampler(source: MeshEmitterSource(
            meshRefs: [], velocity: .normals, emitFrom: .faceCenter, emissionAxis: .zero,
            parts: [Self.triangle, far]
        ))
        #expect(sampler.sample { 0.4 }.position.z == 0)
        #expect(sampler.sample { 0.6 }.position.z == 50)
    }

    @Test func theOtherModesUseTheVerticesAndTheEdges() {
        func place(_ mode: MeshEmitterSource.EmitFrom) -> SIMD3<Float> {
            MeshEmitterSampler(source: MeshEmitterSource(
                meshRefs: [], velocity: .random, emitFrom: mode, emissionAxis: .zero,
                parts: [Self.triangle]
            )).sample { 0 }.position
        }
        #expect(place(.vertices) == .zero)
        #expect(place(.edgeCenter) == SIMD3(1.5, 0, 0))
        #expect(place(.edgeSurface) == .zero)
    }

    @Test func meshSamplerWithoutGeometryUsesOrigin() {
        let source = MeshEmitterSource(
            meshRefs: [], velocity: .random, emitFrom: .faceSurface, emissionAxis: .zero
        )
        #expect(MeshEmitterSampler(source: source).sample { 0.5 }.position == .zero)
    }
}
