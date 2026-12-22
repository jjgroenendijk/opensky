// A scene swap retires the old scene's GPU allocations. The player's rigs share
// meshes and textures with the cell's actors, so a shared allocation must stay
// resident while a rig still draws it. Skips without Metal 4.

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct RendererRetiredRigTests {
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    @MainActor
    func aRetiredSceneKeepsTheAllocationsARigShares() throws {
        let device = try #require(OffscreenRendererFixture.device)
        let shared = try Self.crate(device: device)
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: 64, height: 64,
            scene: RenderScene(instances: [shared]),
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        let rig = StaticRig(render: RenderScene(instances: [shared]))
        renderer.frameInput.rigs = RenderRigs(
            body: rig, arms: nil, visibility: .resolve(mode: .fly, hasBody: true, hasArms: false)
        )
        _ = try renderer.renderOffscreen(width: 64, height: 64)

        try renderer.setScene(RenderScene(instances: []))
        _ = try renderer.renderOffscreen(width: 64, height: 64)
        _ = try renderer.renderOffscreen(width: 64, height: 64)

        let rigAllocations = rig.render.residencyAllocations
        #expect(!rigAllocations.isEmpty)
        for allocation in rigAllocations {
            #expect(renderer.residencySet.containsAllocation(allocation))
        }
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    @MainActor
    func theLocalMapFadesNoReference() throws {
        let device = try #require(OffscreenRendererFixture.device)
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: 64, height: 64, scene: RenderScene(instances: []),
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        renderer.referenceFades = ReferenceFadeDistances(actors: 1, items: 1, objects: 1)
        #expect(renderer.sceneReferenceFades.isOn)
        renderer.frameInput.localMapLook = LocalMapLook(fog: nil)
        #expect(!renderer.sceneReferenceFades.isOn)
        #expect(renderer.effectiveRenderLayers.contains(.terrain))
        renderer.frameInput.localMapLook = LocalMapLook(fog: nil, hidesLand: true)
        #expect(renderer.effectiveRenderLayers == .statics)
    }

    private static func crate(device: any MTLDevice) throws -> RenderPlacement {
        let texture = try OffscreenRendererFixture.solidTexture(device: device)
        let model = Model(
            meshes: [DemoScene.boxMesh(halfWidth: 32, halfDepth: 32, height: 64)],
            materials: [Material.fallback],
            skippedShapeCount: 0
        )
        let render = try RenderModel(device: device, model: model) { _, _ in texture }
        return RenderPlacement(
            model: render, transform: matrix_identity_float4x4,
            bounds: ModelBounds.containing(model: model)
        )
    }
}

@MainActor
private final class StaticRig: RenderRig {
    let render: RenderScene

    init(render: RenderScene) {
        self.render = render
    }

    func publishAnimation(enabled _: Bool) -> Int {
        0
    }
}
