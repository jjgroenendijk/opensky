// Blended rigid shapes leave the opaque list, cast no sun shadow, and draw
// farthest first.

import Metal
@testable import OpenSkyFormatsCore
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct BlendedDrawGroupTests {
    private static let device = MTLCreateSystemDefaultDevice()

    private static var hasDevice: Bool {
        device != nil
    }

    private static func material(
        blended: Bool, threshold: Float? = nil, additive: AdditiveBlend? = nil
    ) -> Material {
        Material(
            diffuseTexture: "texture", normalTexture: nil, uvOffset: .zero, uvScale: SIMD2(1, 1),
            alpha: 1, glossiness: 80, specularColor: SIMD3(1, 1, 1), specularStrength: 0,
            doubleSided: false, alphaBlend: blended, alphaTestThreshold: threshold,
            additiveBlend: additive
        )
    }

    /// One model per placement, so no two placements share a group.
    private static func placement(
        _ material: Material, at position: SIMD3<Float>, device: any MTLDevice
    ) throws -> RenderPlacement {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false
        )
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        let model = Model(
            meshes: [DemoScene.boxMesh(halfWidth: 8, halfDepth: 8, height: 8)],
            materials: [material],
            skippedShapeCount: 0
        )
        return try RenderPlacement(
            model: RenderModel(device: device, model: model) { _, _ in texture },
            transform: MatrixMath.translation(position)
        )
    }

    @Test(.enabled(if: Self.hasDevice))
    func blendedShapeRidesTheAlphaTestedListAndCastsNoShadow() throws {
        let device = try #require(Self.device)
        let scene = try RenderScene(instances: [
            Self.placement(Self.material(blended: false), at: .zero, device: device),
            Self.placement(Self.material(blended: true), at: .zero, device: device)
        ])
        #expect(scene.opaque.count == 1)
        let opaqueCastShadows = scene.opaque.allSatisfy(\.castsShadows)
        #expect(opaqueCastShadows)
        let blended = try #require(scene.alphaTested.first)
        #expect(scene.alphaTested.count == 1)
        #expect(blended.drawsBlended)
        #expect(!blended.castsShadows)
    }

    /// The stretch acts in the shape's own space, so the placement does not move.
    @Test(.enabled(if: Self.hasDevice))
    func aBeamsStretchScalesTheShapeAlongItsOwnY() throws {
        let device = try #require(Self.device)
        var placement = try Self.placement(
            Self.material(blended: false), at: SIMD3(100, 0, 0), device: device
        )
        placement.shapeStretch = 2
        let scene = RenderScene(instances: [placement])
        let matrix = try #require(scene.opaque.first?.instances.first?.modelMatrix)
        #expect(simd_length(matrix.columns.1) == 2)
        #expect(simd_length(matrix.columns.0) == 1)
        #expect(matrix.columns.3 == SIMD4(100, 0, 0, 1))
    }

    @Test(.enabled(if: Self.hasDevice))
    func blendedGroupsDrawFarthestFirst() throws {
        let device = try #require(Self.device)
        let scene = try RenderScene(instances: [
            Self.placement(Self.material(blended: true), at: SIMD3(100, 0, 0), device: device),
            Self.placement(
                Self.material(blended: false, threshold: 0.5),
                at: .zero,
                device: device
            ),
            Self.placement(Self.material(blended: true), at: SIMD3(900, 0, 0), device: device),
            Self.placement(Self.material(blended: true), at: SIMD3(400, 0, 0), device: device)
        ])
        let order = Renderer.blendedDrawOrder(scene.alphaTested, eye: .zero)
        #expect(order.map { scene.alphaTested[$0].lightingCenter.x } == [900, 400, 100])
    }

    /// A lit sky static has no blend of its own, so only its fade moves it to the blended pass.
    @Test(.enabled(if: Self.hasDevice))
    func aFadingSkyStaticDrawsBlended() throws {
        let device = try #require(Self.device)
        var cloud = try Self.placement(Self.material(blended: false), at: .zero, device: device)
        cloud.skyStatic = 0x200
        let scene = RenderScene(instances: [cloud])
        #expect(scene.opaque.isEmpty)
        #expect(scene.drawCount == 2)
        let group = try #require(scene.alphaTested.first)
        #expect(group.castsShadows)
        let order = { Renderer.blendedDrawOrder([group], eye: .zero, skyFades: $0) }
        #expect(order([:]).isEmpty)
        #expect(order([0x300: 0.5]).isEmpty)
        #expect(order([0x200: 0.5]) == [0])
        #expect(order([0x200: 1]).isEmpty)
        let merged = RenderScene(merging: [scene, scene])
        #expect(merged.alphaTested.first?.instances.map(\.skyStatic) == [0x200, 0x200])
    }

    /// Whole debris keeps its own pass, and shares no group with a piece that fades.
    @Test(.enabled(if: Self.hasDevice))
    func fadingDebrisDrawsBlended() throws {
        let device = try #require(Self.device)
        let whole = try Self.placement(Self.material(blended: false), at: .zero, device: device)
        var fading = whole
        fading.alphaFade = 0.5
        let scene = RenderScene(instances: [whole, fading])
        #expect(scene.opaque.flatMap(\.instances).map(\.alphaFade) == [0])
        #expect(scene.alphaTested.flatMap(\.instances).map(\.alphaFade) == [0.5])
        #expect(Renderer.blendedDrawOrder(scene.alphaTested, eye: .zero) == [0])
    }

    /// A glow card adds light, so it draws blended even with an alpha test.
    @Test(.enabled(if: Self.hasDevice))
    func anAdditiveShapeDrawsBlendedAndCastsNoShadow() throws {
        let device = try #require(Self.device)
        let glow = Self.material(blended: true, threshold: 0.1, additive: .sourceAlpha)
        let scene = try RenderScene(instances: [Self.placement(glow, at: .zero, device: device)])
        let group = try #require(scene.alphaTested.first)
        #expect(group.drawsBlended)
        #expect(group.material.additiveBlend == .sourceAlpha)
        #expect(!group.castsShadows)
    }
}
