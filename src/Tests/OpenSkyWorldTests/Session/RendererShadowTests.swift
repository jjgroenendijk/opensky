// Cascaded sun-shadow integration: offscreen A/B renders of a synthetic ground
// and caster. Shadows darken the receiver under the caster, only ever darken,
// leave the sky alone, and disabling them matches a never-enabled baseline.
// Skips without a Metal 4 device.

import Foundation
import Metal
import MetalKit
import OpenSkyFormatsCore
@testable import OpenSkyRendering
import OpenSkyShaderTypes
import OpenSkyTagsTesting
import OpenSkyWorldFixtures
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct RendererShadowTests {
    /// Untagged casters are fixed, so the per-frame merge has nothing left to walk,
    /// and the fixed union still reaches the far tower.
    @Test(.enabled(if: ShadowSceneFixture.hasMetal4Device))
    @MainActor
    func casterBoundsKeepUntaggedCastersFixed() throws {
        let device = try #require(ShadowSceneFixture.device)
        let scene = try ShadowSceneFixture.cullingScene(device: device)
        let casters = ShadowCasterBounds(scene: scene)
        #expect(casters.movable.isEmpty)
        #expect(!casters.isUnbounded)
        let fixed = try #require(casters.fixed)
        #expect(fixed.max.x >= 200_000)
        #expect(fixed.min.x <= 0)
    }

    /// The shadow draw turns the bones with the scene pass's values and the tree clock.
    @Test(.enabled(if: ShadowSceneFixture.hasMetal4Device))
    @MainActor
    func aSkinnedTreesShadowTakesItsBones() throws {
        let device = try #require(ShadowSceneFixture.device)
        let scene = try ShadowSceneFixture.cullingScene(device: device)
        let group = try #require(scene.opaque.first)
        #expect(group.treeBones.amplitude == .zero, "a mesh without a skin has no bones")
        let caster = ShadowCaster(
            material: group.material,
            bones: (SIMD4(0.1, 0.2, 0.3, 1), SIMD4(1, 2, 3, 0)), treeClock: 12
        )
        let uniforms = caster.uniforms(lightViewProjection: matrix_identity_float4x4)
        #expect(uniforms.treeBoneAmplitude == SIMD4(0.1, 0.2, 0.3, 1))
        #expect(uniforms.treeBoneFrequency == SIMD4(1, 2, 3, 12))
    }

    @Test(.enabled(if: ShadowSceneFixture.hasMetal4Device))
    @MainActor
    func noTreeMovesInAComplexScene() throws {
        let device = try #require(ShadowSceneFixture.device)
        let renderer = try ShadowSceneFixture.makeRenderer(device: device)
        let start = renderer.treeClock.seconds
        renderer.frameInput.isSceneComplex = true
        renderer.updateAnimations(deltaTime: 0.02)
        #expect(renderer.treeClock.seconds == start)
        renderer.frameInput.isSceneComplex = false
        renderer.updateAnimations(deltaTime: 0.02)
        #expect(renderer.treeClock.seconds > start)
    }

    @Test(.enabled(if: ShadowSceneFixture.hasMetal4Device))
    @MainActor
    func shadowsDarkenReceiverUnderCasterAndSpareSky() throws {
        let device = try #require(ShadowSceneFixture.device)
        let renderer = try ShadowSceneFixture.makeRenderer(device: device)

        renderer.sunShadowsEnabled = true
        let onTexture = try renderer.renderOffscreen(
            width: ShadowSceneFixture.width,
            height: ShadowSceneFixture.height
        )
        let on = ShadowSceneFixture.readPixels(texture: onTexture)

        renderer.sunShadowsEnabled = false
        let offTexture = try renderer.renderOffscreen(
            width: ShadowSceneFixture.width,
            height: ShadowSceneFixture.height
        )
        let off = ShadowSceneFixture.readPixels(texture: offTexture)

        // Shadows only ever remove the direct sun term: no channel may be
        // brighter with shadows on (allow 1 LSB of rounding).
        var brighter = 0
        var darkerPixels = 0
        for pixel in stride(from: 0, to: on.count, by: 4) {
            var pixelDarker = 0
            for channel in 0 ..< 3 {
                let onValue = Int(on[pixel + channel])
                let offValue = Int(off[pixel + channel])
                if onValue > offValue + 1 {
                    brighter += 1
                }
                pixelDarker += offValue - onValue
            }
            if pixelDarker > 40 {
                darkerPixels += 1
            }
        }
        #expect(brighter == 0, "shadows brightened \(brighter) channels — sun term math wrong")
        #expect(
            darkerPixels > 50,
            "only \(darkerPixels) pixels darkened — caster cast no visible shadow"
        )

        // The procedural sky ignores shadows entirely: the top band must be
        // bit-identical between the two renders.
        let topBand = ShadowSceneFixture.width * 6 * 4
        var skyDifferences = 0
        for index in 0 ..< topBand where on[index] != off[index] {
            skyDifferences += 1
        }
        #expect(skyDifferences == 0, "sky band changed with shadows — non-receiver was shaded")
    }

    @Test(.enabled(if: ShadowSceneFixture.hasMetal4Device))
    @MainActor
    func disabledShadowsMatchNeverEnabledBaseline() throws {
        let device = try #require(ShadowSceneFixture.device)

        // Enable shadows (populates the shadow map), then disable and render.
        let toggled = try ShadowSceneFixture.makeRenderer(device: device)
        toggled.sunShadowsEnabled = true
        _ = try toggled.renderOffscreen(
            width: ShadowSceneFixture.width,
            height: ShadowSceneFixture.height
        )
        toggled.sunShadowsEnabled = false
        let afterToggle = try ShadowSceneFixture.readPixels(
            texture: toggled.renderOffscreen(
                width: ShadowSceneFixture.width,
                height: ShadowSceneFixture.height
            )
        )

        // A renderer that never enabled shadows, matched frame count.
        let baseline = try ShadowSceneFixture.makeRenderer(device: device)
        baseline.sunShadowsEnabled = false
        _ = try baseline.renderOffscreen(
            width: ShadowSceneFixture.width,
            height: ShadowSceneFixture.height
        )
        let never = try ShadowSceneFixture.readPixels(
            texture: baseline.renderOffscreen(
                width: ShadowSceneFixture.width,
                height: ShadowSceneFixture.height
            )
        )

        var differences = 0
        for index in afterToggle.indices where afterToggle[index] != never[index] {
            differences += 1
        }
        #expect(differences == 0, "disabling shadows left \(differences) stale pixels")
    }
}
