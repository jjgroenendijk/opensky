// What a shadow light tells the scene shader: its bias, its slice, and its axes.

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
        #expect(Self.bias(.omni(.world), 1, radius: 1000) == 0.25)
        #expect(Self.bias(.hemisphere(.world), 1, radius: 1000) == 0.25)
        #expect(abs(Self.bias(.omni(.world), 30.64, radius: 1500) - 11.49) < 0.001)
    }

    private static func light(_ shape: PointShadowShape, casts: Bool = true) -> RenderPointLight {
        var light = RenderPointLight(
            position: .zero, radius: 500, color: .one, falloffExponent: 1, castsShadows: casts
        )
        light.shadowShape = shape
        return light
    }

    private static let spot = PointShadowShape.spot(PointShadowSpot(
        forward: [0, 0, -1], halfAngle: 0.5, nearClip: 5, edgeExponent: 1
    ))

    /// Only a spot has planes and a receiver offset; without a slice there is no depth test.
    @Test func aLightReadsItsOwnSlice() {
        let frame = PointShadowFrame(slices: [7: 2, 8: 3])
        #expect(frame.uniform(sceneIndex: 7, light: Self.light(.omni(.world))) == [2, 0, 0, 0])
        #expect(
            frame.uniform(sceneIndex: 8, light: Self.light(Self.spot))
                == [3, 5, 500, PointShadowMath.receiverOffset]
        )
        #expect(frame.uniform(sceneIndex: 9, light: Self.light(Self.spot)).x == -1)
        #expect(frame.uniform(sceneIndex: nil, light: Self.light(Self.spot)).x == -1)
    }

    @Test func theAxesAndTheShapeCodeReachTheShader() {
        let axes = PointShadowAxes(forward: [0, 1, 0], up: [0, 0, 1])
        #expect(PointShadowFrame.axis(of: Self.light(.omni(axes))) == [0, 1, 0, 0])
        #expect(PointShadowFrame.axis(of: Self.light(.hemisphere(axes))) == [0, 1, 0, 1])
        #expect(PointShadowFrame.axis(of: Self.light(.hemisphere(axes), casts: false)).w == 0)
        #expect(PointShadowFrame.axis(of: Self.light(Self.spot)) == [0, 0, -1, 2])
        #expect(PointShadowFrame.up(of: Self.light(.hemisphere(axes))) == [0, 0, 1, 0])
        #expect(PointShadowFrame.up(of: Self.light(Self.spot)) == [0, 0, 1, 0])
    }
}
