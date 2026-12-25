// A light takes its place and its turn from the node it hangs on.

@testable import OpenSkyRenderCore
import simd
import Testing

struct LightMountTests {
    /// Moved to (1, 2, 3) and turned a quarter about Z, so +X points along +Y.
    private static let turned = float4x4(columns: (
        SIMD4(0, 1, 0, 0), SIMD4(-1, 0, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(1, 2, 3, 1)
    ))
    private static let axes = PointShadowAxes(forward: SIMD3(0, 1, 0), up: SIMD3(-1, 0, 0))
    private static let spot = PointShadowSpot(
        forward: SIMD3(1, 0, 0), halfAngle: 0.5, nearClip: 4, edgeExponent: 2
    )

    private static func light(_ shape: PointShadowShape) -> RenderPointLight {
        var light = RenderPointLight(position: .zero, radius: 100, color: .one, falloffExponent: 1)
        light.shadowShape = shape
        return light
    }

    @Test(arguments: [
        (PointShadowShape.omni(.world), PointShadowShape.omni(Self.axes)),
        (.hemisphere(.world), .hemisphere(Self.axes)),
        (.spot(Self.spot), .spot(PointShadowSpot(
            forward: SIMD3(0, 1, 0), halfAngle: 0.5, nearClip: 4, edgeExponent: 2
        )))
    ])
    func theLightMovesAndTurnsWithItsNode(rest: PointShadowShape, turned: PointShadowShape) {
        var light = Self.light(rest)
        let mount = LightMount()
        light.mount = mount
        #expect(light.onNode == light)
        mount.publish(Self.turned)
        #expect(light.onNode.position == SIMD3(1, 2, 3))
        #expect(light.onNode.shadowShape == turned)
    }

    @Test func aLightWithoutAMovingNodeStays() {
        let light = Self.light(.spot(Self.spot))
        #expect(light.onNode == light)
        #expect(LightMount() != LightMount())
    }
}
