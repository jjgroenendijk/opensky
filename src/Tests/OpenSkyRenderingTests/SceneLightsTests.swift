// The lights of a scene follow the animated nodes they hang on.

import OpenSkyRenderCore
@testable import OpenSkyRendering
import simd
import Testing

struct SceneLightsTests {
    private static func light(at x: Float, mount: LightMount? = nil) -> RenderPointLight {
        var light = RenderPointLight(
            position: SIMD3(x, 0, 0), radius: 100, color: .one, falloffExponent: 1
        )
        light.mount = mount
        return light
    }

    private static func place(_ x: Float) -> float4x4 {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = SIMD4(x, 0, 0, 1)
        return matrix
    }

    @Test func aLightMovesOnlyWhenItsNodeMoved() {
        let mount = LightMount()
        let scene = RenderScene(
            instances: [], pointLights: [Self.light(at: 5), Self.light(at: 10, mount: mount)]
        )
        #expect(!scene.lights.followNodes())
        mount.publish(Self.place(900))
        #expect(scene.pointLights.map(\.position.x) == [5, 10])
        #expect(scene.lights.followNodes())
        #expect(scene.pointLights.map(\.position.x) == [5, 900])
        #expect(!scene.lights.followNodes())
        let pick = scene.reachingPointLightPick(
            center: SIMD3(900, 0, 0), boundRadius: 1, limit: 7
        )
        #expect(pick.count == 1 && pick.indices[0] == 1)
    }

    /// A merged scene starts from the place the node has now, and follows it further.
    @Test func aMergedSceneKeepsTheMovingLight() {
        let mount = LightMount()
        let scene = RenderScene(instances: [], pointLights: [Self.light(at: 10, mount: mount)])
        mount.publish(Self.place(20))
        let merged = RenderScene(merging: [scene]).excludingDynamicReferences([])
        #expect(merged.pointLights.map(\.position.x) == [20])
        mount.publish(Self.place(30))
        #expect(merged.lights.followNodes())
        #expect(merged.pointLights.map(\.position.x) == [30])
    }

    @Test func stillLightsHaveNothingToFollow() {
        let scene = RenderScene(instances: [], pointLights: [Self.light(at: 5)])
        #expect(!scene.lights.followNodes())
        #expect(scene.pointLights == [Self.light(at: 5)])
    }
}
