// Draws one box that fills the frame with a material whose maps are single colours, and
// reads the middle pixel. Two materials that should look alike then compare as numbers.

import Metal
import MetalKit
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
@testable import OpenSkyRenderResources
import simd
import Testing

@MainActor
enum SurfaceProbe {
    private static let size = 64

    static func material(
        shading: SurfaceShading = SurfaceShading(), tintTexture: String? = nil,
        tintsSkin: Bool = false, tintsHair: Bool = false, isFaceGen: Bool = false
    ) -> Material {
        Material(
            diffuseTexture: "diffuse", normalTexture: nil, uvOffset: .zero,
            uvScale: SIMD2(1, 1), alpha: 1, glossiness: 0, specularColor: .zero,
            specularStrength: 0, doubleSided: false, alphaBlend: false, alphaTestThreshold: nil,
            tintTexture: tintTexture, tintsSkin: tintsSkin, tintsHair: tintsHair,
            isFaceGen: isFaceGen, shading: shading
        )
    }

    /// The middle pixel as (red, green, blue). `maps` holds stored values from 0 to 1.
    static func pixel(
        _ material: Material, maps: [String: SIMD3<Float>],
        vertexColour: SIMD3<Float> = .one, ambient: Float = 0.8
    ) throws -> SIMD3<Int> {
        let device = try #require(OffscreenRendererFixture.device)
        let placeholder = SIMD3<Float>(repeating: 128) / 255
        let box = DemoScene.boxMesh(halfWidth: 200, halfDepth: 200, height: 200)
        let mesh = ModelSurfaceOverride.mesh(
            box, colors: Array(repeating: SIMD4(vertexColour, 1), count: box.positions.count),
            materialSlot: 0
        )
        let textures = try [TextureUsage.color, .data].map { usage in
            try maps.merging(["": placeholder]) { map, _ in map }.mapValues {
                try texture($0, usage: usage, device: device)
            }
        }
        let missing = try textures.map { try #require($0[""]) }
        let model = try RenderModel(
            device: device,
            model: Model(meshes: [mesh], materials: [material], skippedShapeCount: 0)
        ) { key, usage in
            let index = usage == .data ? 1 : 0
            return key.flatMap { textures[index][$0] } ?? missing[index]
        }
        let camera = SceneCamera(
            eye: SIMD3(0, -700, 100), target: SIMD3(0, 0, 100),
            sunDirection: SceneCamera.demo.sunDirection, sunColor: .zero,
            ambientColor: SIMD3(repeating: ambient)
        )
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: size, height: size,
            scene: RenderScene(instances: [
                RenderPlacement(model: model, transform: matrix_identity_float4x4)
            ]),
            camera: camera, shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        renderer.shadowQuality = .off
        renderer.frameInput.isPaused = true
        let pixels = try OffscreenRendererFixture.render(renderer, width: size, height: size)
        let offset = (size / 2 * size + size / 2) * 4
        // The target is BGRA.
        return SIMD3(Int(pixels[offset + 2]), Int(pixels[offset + 1]), Int(pixels[offset]))
    }

    private static func texture(
        _ value: SIMD3<Float>, usage: TextureUsage, device: any MTLDevice
    ) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: usage == .data ? .rgba8Unorm : .rgba8Unorm_srgb,
            width: 1, height: 1, mipmapped: false
        )
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        let bytes = (value * 255).rounded(.toNearestOrAwayFromZero)
        let pixel = [UInt8(bytes.x), UInt8(bytes.y), UInt8(bytes.z), 255]
        unsafe texture.replace(
            region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: pixel, bytesPerRow: 4
        )
        return texture
    }

    /// The largest difference of one channel, in steps of 255.
    static func difference(_ first: SIMD3<Int>, _ second: SIMD3<Int>) -> Int {
        (0 ..< 3).map { abs(first[$0] - second[$0]) }.max() ?? 0
    }
}
