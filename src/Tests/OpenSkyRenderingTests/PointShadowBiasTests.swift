// The stored shadow bias is scaled to a share of the light's radius.

import OpenSkyRenderCore
@testable import OpenSkyRendering
import Testing

@MainActor
struct PointShadowBiasTests {
    private static func bias(_ shape: PointShadowShape, _ stored: Float, radius: Float) -> Float {
        var light = RenderPointLight(
            position: .zero, radius: radius, color: .one, falloffExponent: 1,
            castsShadows: true, shadowDepthBias: stored
        )
        light.shadowShape = shape
        return PointShadowFrame.cone(of: light, shadowDistance: 0).z
    }

    @Test func theBiasGrowsWithTheRadius() {
        #expect(Self.bias(.omni, 1, radius: 1000) == 0.25)
        #expect(Self.bias(.hemisphere(forward: [0, 0, -1]), 1, radius: 1000) == 0.25)
        #expect(abs(Self.bias(.omni, 30.64, radius: 1500) - 11.49) < 0.001)
    }
}
