// Where the sun's shadow cascades start and end, and what each view holds.

@testable import OpenSkyFormatsCore
@testable import OpenSkyRenderCore
import simd
import Testing

struct ShadowCascadeMathTests {
    // MARK: - splitDistances

    @Test func twoSlicesEndWhereTheGamePutsThem() {
        let splits = ShadowCascadeMath.splitDistances(near: 15, far: 8000, count: 2)
        #expect(splits.count == 2)
        #expect(abs(splits[0] - 751) < 2)
        #expect(abs(splits[1] - 8100) < 0.1)
    }

    @Test func aShortDistanceSharesItselfEvenly() {
        // The first slice takes half of 2000, not 1250.
        let splits = ShadowCascadeMath.splitDistances(near: 10, far: 2000, count: 2)
        #expect(abs(splits[0] - ((10 + 1990 * 0.5) + 10 * sqrtf(200)) / 2 - 100) < 0.1)
    }

    @Test func oneSliceTakesTheWholeDistance() {
        let splits = ShadowCascadeMath.splitDistances(near: 1, far: 250, count: 1)
        #expect(splits.count == 1)
        #expect(abs((splits.first ?? 0) - 350) < 1e-2)
    }

    @Test func splitDistancesDegenerateInputDoesNotCrash() {
        // far < near and count < 1 both clamp to a sane result.
        let splits = ShadowCascadeMath.splitDistances(near: 100, far: 10, count: 0)
        #expect(splits.count == 1)
        #expect((splits.first ?? 0).isFinite)
    }

    // MARK: - orthographic

    @Test func orthographicMapsCenterToNdcOrigin() {
        let ortho = MatrixMath.orthographic(OrthographicBounds(
            left: -10,
            right: 30,
            bottom: -4,
            top: 16,
            nearZ: 1,
            farZ: 100
        ))
        let center = ortho * SIMD4<Float>(10, 6, -50.5, 1)
        #expect(abs(center.x / center.w) < 1e-5)
        #expect(abs(center.y / center.w) < 1e-5)
    }

    @Test func orthographicMapsEdgesToNdcCorners() {
        let ortho = MatrixMath.orthographic(OrthographicBounds(
            left: -2,
            right: 6,
            bottom: -3,
            top: 5,
            nearZ: 1,
            farZ: 50
        ))
        let low = ortho * SIMD4<Float>(-2, -3, -1, 1)
        let high = ortho * SIMD4<Float>(6, 5, -1, 1)
        #expect(abs(low.x + 1) < 1e-5)
        #expect(abs(low.y + 1) < 1e-5)
        #expect(abs(high.x - 1) < 1e-5)
        #expect(abs(high.y - 1) < 1e-5)
    }

    @Test func orthographicMapsNearToZeroAndFarToOne() {
        let ortho = MatrixMath.orthographic(OrthographicBounds(
            left: -1,
            right: 1,
            bottom: -1,
            top: 1,
            nearZ: 0.5,
            farZ: 200
        ))
        let near = ortho * SIMD4<Float>(0, 0, -0.5, 1)
        let far = ortho * SIMD4<Float>(0, 0, -200, 1)
        #expect(abs(near.z / near.w) < 1e-5)
        #expect(abs(far.z / far.w - 1) < 1e-5)
    }

    // MARK: - makeCascades

    private static let fovY: Float = .pi / 3
    private static let aspect: Float = 16.0 / 9.0
    private static let nearPlane: Float = 10
    private static let shadowDistance: Float = 8000
    private static let resolution = 2048
    // Camera above the world looking straight down -Z; sun travels straight down.
    private static let cameraToWorld = MatrixMath.translation(SIMD3<Float>(120, -60, 400))
    private static let sun = SIMD3<Float>(0, 0, -1)

    private func cascades(cameraToWorld: simd_float4x4 = Self.cameraToWorld) -> [ShadowCascade] {
        ShadowCascadeMath.makeCascades(Self.request(cameraToWorld: cameraToWorld))
    }

    private static func request(cameraToWorld: simd_float4x4) -> ShadowCascadeRequest {
        ShadowCascadeRequest(
            cameraToWorld: cameraToWorld,
            fovYRadians: fovY,
            aspectRatio: aspect,
            nearPlane: nearPlane,
            shadowDistance: shadowDistance,
            sunDirection: sun,
            cascadeCount: 2,
            shadowMapResolution: resolution
        )
    }

    private func sliceCorners(for cascade: ShadowCascade) -> [SIMD3<Float>] {
        ShadowCascadeMath.sliceCorners(
            cameraToWorld: Self.cameraToWorld,
            tanHalfFovY: tanf(Self.fovY * 0.5),
            aspectRatio: Self.aspect,
            slice: (cascade.splitNear, cascade.splitFar)
        )
    }

    @Test func theSlicesShareTheOverlap() {
        let result = cascades()
        #expect(result.count == 2)
        #expect(result[0].splitNear == Self.nearPlane)
        #expect(abs(result[0].splitFar - result[1].splitNear - 100) < 1e-3)
        #expect(abs(result[1].splitFar - 8100) < 0.1)
    }

    @Test func makeCascadesEncloseSliceCornersInNdc() {
        for cascade in cascades() {
            for corner in sliceCorners(for: cascade) {
                let clip = cascade.viewProjection * SIMD4<Float>(corner.x, corner.y, corner.z, 1)
                let ndc = SIMD3<Float>(clip.x, clip.y, clip.z) / clip.w
                #expect(ndc.x >= -1.0001 && ndc.x <= 1.0001)
                #expect(ndc.y >= -1.0001 && ndc.y <= 1.0001)
                #expect(ndc.z >= -0.0001 && ndc.z <= 1.0001)
            }
        }
    }

    /// A caster in front of the near plane is flattened onto it, so only the caster view must
    /// hold it, up to the light's eye.
    @Test func theCasterViewReachesBackToTheLightsEye() {
        for cascade in cascades() {
            for corner in sliceCorners(for: cascade) {
                let near = SIMD4(corner - Self.sun * 12000, 1)
                #expect((cascade.casterViewProjection * near).z >= 0)
                #expect((cascade.viewProjection * near).z < 0)
                let behind = SIMD4(corner - Self.sun * 40000, 1)
                #expect((cascade.casterViewProjection * behind).z < 0)
            }
        }
    }

    /// 0.0045 of the first slice's range and 0.005 of the next, 40 units of room included.
    @Test func theBiasIsAShareOfTheSlicesDepth() {
        for (cascade, share) in zip(cascades(), [Float(0.0045), 0.005]) {
            // The sun looks straight down, as the camera does.
            let range = cascade.splitFar - cascade.splitNear + 40
            #expect(abs(1 / cascade.depthRow - range) < 0.5)
            #expect(abs(cascade.depthBias / cascade.depthRow - share * range) < 0.01)
        }
    }

    /// The margin deepens the view, and the bias keeps its length in units.
    @Test func theMarginLeavesTheBiasInUnitsAlone() {
        var request = Self.request(cameraToWorld: Self.cameraToWorld)
        let plain = ShadowCascadeMath.makeCascades(request)[1]
        request.farCascadeMargin = 0.1
        let wide = ShadowCascadeMath.makeCascades(request)[1]
        #expect(wide.depthRow < plain.depthRow)
        #expect(abs(wide.depthBias / wide.depthRow - plain.depthBias / plain.depthRow) < 0.02)
    }

    @Test func makeCascadesProduceFiniteMatricesForStraightDownSun() {
        for cascade in cascades() {
            for column in 0 ..< 4 {
                #expect(cascade.viewProjection[column].x.isFinite)
                #expect(cascade.viewProjection[column].y.isFinite)
                #expect(cascade.viewProjection[column].z.isFinite)
                #expect(cascade.viewProjection[column].w.isFinite)
            }
        }
    }

    // MARK: - texel snapping

    /// The edge of a still shadow stays in place while the camera moves and turns.
    @Test func aStillPointMovesByWholeTexels() {
        let point = SIMD4<Float>(140, -80, 200, 1)
        let turned = MatrixMath.translation(SIMD3(123.37, -61.81, 402.4))
            * MatrixMath.rotation(radians: 0.3, axis: SIMD3(1, 0, 0))
        for (base, moved) in zip(cascades(), cascades(cameraToWorld: turned)) {
            let shift = moved.viewProjection * point - base.viewProjection * point
            // Clip runs over 2 for a map that holds two texels more than its square.
            for texels in [shift.x, shift.y].map({ $0 * Float(Self.resolution + 2) / 2 }) {
                #expect(abs(texels - texels.rounded()) < 0.05)
            }
        }
    }

    // MARK: - lightUp switch

    @Test func lightUpSwitchesWhenSunIsVertical() {
        #expect(ShadowCascadeMath.lightUp(SIMD3<Float>(0, 0, -1)) == SIMD3<Float>(1, 0, 0))
        #expect(ShadowCascadeMath.lightUp(SIMD3<Float>(0, 0, 1)) == SIMD3<Float>(1, 0, 0))
        #expect(ShadowCascadeMath.lightUp(SIMD3<Float>(0, 1, 0)) == SIMD3<Float>(0, 0, 1))
        let slanted = simd_normalize(SIMD3<Float>(0.4, 0.3, -0.8))
        #expect(ShadowCascadeMath.lightUp(slanted) == SIMD3<Float>(0, 0, 1))
    }
}

nonisolated extension ShadowCascade {
    /// Depth per world unit along the sun.
    fileprivate var depthRow: Float {
        simd_length(SIMD3(
            viewProjection.columns.0.z, viewProjection.columns.1.z, viewProjection.columns.2.z
        ))
    }
}
