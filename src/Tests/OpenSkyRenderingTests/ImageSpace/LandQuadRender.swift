// One flat quad of land drawn offscreen into a float target, read back at its centre as the
// game's stored colour value. Needs Metal 4.

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
import OpenSkyRenderCore
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
import simd
import Testing

@MainActor
struct LandQuadRender {
    private static let width = 320
    private static let height = 240
    static let point = SIMD3<Float>(256, 256, 0)
    /// The land texture: each stored channel and the alpha, which is the snow mask.
    static let texel: Float = 200 / 255
    /// The scale of a lit colour in the game's composite.
    static let outputScale: Float = 0.8333333

    let camera: SceneCamera
    let lighting: RenderLighting
    var isSnow = false
    var runsSubsurface = false
    var usesNormalMaps = false

    func storedColour() throws -> SIMD3<Float> {
        let device = try #require(OffscreenRendererFixture.device)
        let view = OffscreenRendererFixture.pausedView(
            device: device, width: Self.width, height: Self.height
        )
        Renderer.prepareColorTarget(of: view)
        let renderer = try Renderer(
            rendering: view, scene: scene(device: device), camera: camera,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        renderer.terrainNormalMapsEnabled = usesNormalMaps
        renderer.surfaceFeatures.improvedSnow = true
        renderer.postEffects.snowSubsurface = runsSubsurface
        renderer.postEffects.ambientOcclusion = false
        let texture = try renderer.renderOffscreen(width: Self.width, height: Self.height)
        #expect(renderer.imageSpacePass.snowSubsurface.runs == runsSubsurface)
        let pixel = try #require(OffscreenRendererFixture.project(
            Self.point, camera: camera, width: Self.width, height: Self.height
        ))
        var texel = [Float16](repeating: 0, count: 4)
        unsafe texture.getBytes(
            &texel, bytesPerRow: Self.width * 8, from: MTLRegionMake2D(pixel.x, pixel.y, 1, 1),
            mipmapLevel: 0
        )
        return SIMD3(
            pow(Float(texel[0]), 1 / 2.2), pow(Float(texel[1]), 1 / 2.2),
            pow(Float(texel[2]), 1 / 2.2)
        )
    }

    private func scene(device: any MTLDevice) throws -> RenderScene {
        let texture = try OffscreenRendererFixture.solidTexture(device: device)
        let mesh = DemoScene.planeMesh(halfSize: 1000, uvRepeat: 1)
        let weights = [SIMD4<Float>](repeating: .zero, count: mesh.positions.count * 2)
        let buffer = unsafe device.makeBuffer(
            bytes: weights, length: weights.count * MemoryLayout<SIMD4<Float>>.stride,
            options: .storageModeShared
        )
        let item = try TerrainDrawItem(
            mesh: RenderMesh(device: device, mesh: mesh),
            weightsBuffer: #require(buffer),
            material: RenderMaterial(material: .fallback, textureProvider: { _, _ in texture }),
            layerTextures: [],
            normals: TerrainNormalMaps(base: Self.flatNormal(device: device), layers: []),
            modelMatrix: matrix_identity_float4x4, normalMatrix: matrix_identity_float4x4,
            bounds: nil, snowLayers: isSnow ? TerrainDrawItem.snowBaseBit : 0
        )
        return RenderScene(instances: [], terrain: [item], lighting: lighting)
    }

    /// A normal map that points up, with a full specular mask in its alpha.
    private static func flatNormal(device: any MTLDevice) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false
        )
        descriptor.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        let bytes: [UInt8] = [128, 128, 255, 255]
        unsafe texture.replace(
            region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: bytes, bytesPerRow: 4
        )
        return texture
    }
}
