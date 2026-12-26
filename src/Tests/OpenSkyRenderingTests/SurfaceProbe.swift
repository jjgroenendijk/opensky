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
    /// Odd, so the middle pixel looks exactly along the camera axis.
    private static let size = 65

    static func material(
        shading: SurfaceShading = SurfaceShading(), tintTexture: String? = nil,
        tintsSkin: Bool = false, tintsHair: Bool = false, isFaceGen: Bool = false,
        specular: SIMD3<Float> = .zero, glossiness: Float = 0, normalTexture: String? = nil,
        diffuseTexture: String = "diffuse"
    ) -> Material {
        Material(
            diffuseTexture: diffuseTexture, normalTexture: normalTexture, uvOffset: .zero,
            uvScale: SIMD2(1, 1), alpha: 1, glossiness: glossiness, specularColor: specular,
            specularStrength: 1, doubleSided: false, alphaBlend: false, alphaTestThreshold: nil,
            tintTexture: tintTexture, tintsSkin: tintsSkin, tintsHair: tintsHair,
            isFaceGen: isFaceGen, shading: shading
        )
    }

    /// What lights the box. `normal` replaces the normals of the mesh.
    struct Light {
        var ambient: Float = 0.8
        var toSun = SIMD3<Float>(0, 0, 1)
        var sun: SIMD3<Float> = .zero
        var normal: SIMD3<Float>?
    }

    /// Where the box counts as being for the distance fades, whose multiplier is 6.
    struct Distance {
        var units: Float
        var gpuCulling: Bool
    }

    /// The middle pixel as (red, green, blue). `maps` holds stored values from 0 to 1. The
    /// texture `topOnly` holds its value in its upper half and is black below.
    static func pixel(
        _ material: Material, maps: [String: SIMD3<Float>],
        vertexColour: SIMD3<Float> = .one, light: Light = Light(),
        distance: Distance? = nil
    ) throws -> SIMD3<Int> {
        let device = try #require(OffscreenRendererFixture.device)
        // As the renderer's own: grey for a colour map, flat for a normal map.
        let placeholders = [SIMD3<Float>(128, 128, 128), SIMD3(128, 128, 255)].map { $0 / 255 }
        let box = DemoScene.boxMesh(halfWidth: 200, halfDepth: 200, height: 200)
        let mesh = Mesh(
            name: box.name, transform: box.transform, positions: box.positions,
            normals: light.normal.map { Array(repeating: $0, count: box.positions.count) }
                ?? box.normals,
            tangents: box.tangents, bitangents: box.bitangents, uvs: box.uvs,
            colors: Array(repeating: SIMD4(vertexColour, 1), count: box.positions.count),
            indices: box.indices, materialSlot: 0
        )
        let usages: [TextureUsage] = [.color, .data]
        let textures = try zip(usages, placeholders).map { usage, placeholder in
            var made: [String: any MTLTexture] = [:]
            let values = maps.merging(["": placeholder]) { map, _ in map }
            for (key, value) in values {
                made[key] = try texture(
                    value, topOnly: key == "topOnly", usage: usage, device: device
                )
            }
            return made
        }
        let cubes = try maps.mapValues { try cube($0, device: device) }
        let missing = try textures.map { try #require($0[""]) }
        let model = try RenderModel(
            device: device,
            model: Model(meshes: [mesh], materials: [material], skippedShapeCount: 0)
        ) { key, usage in
            if usage == .cube, let cube = key.flatMap({ cubes[$0] }) {
                return cube
            }
            let index = usage == .data ? 1 : 0
            return key.flatMap { textures[index][$0] } ?? missing[index]
        }
        let camera = SceneCamera(
            eye: SIMD3(0, -700, 100), target: SIMD3(0, 0, 100),
            sunDirection: -light.toSun, sunColor: light.sun,
            ambientColor: SIMD3(repeating: light.ambient)
        )
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: size, height: size,
            scene: RenderScene(instances: [
                RenderPlacement(
                    model: model, transform: matrix_identity_float4x4,
                    bounds: distance.map { bounds(eye: camera.eye, units: $0.units) }
                )
            ]),
            camera: camera, shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        renderer.shadowQuality = .off
        renderer.frameInput.isPaused = true
        renderer.referenceFades = ReferenceFadeDistances(actors: 6, items: 6, objects: 6)
        renderer.gpuCullingEnabled = distance?.gpuCulling ?? false
        let pixels = try OffscreenRendererFixture.render(renderer, width: size, height: size)
        let offset = (size / 2 * size + size / 2) * 4
        // The target is BGRA.
        return SIMD3(Int(pixels[offset + 2]), Int(pixels[offset + 1]), Int(pixels[offset]))
    }

    /// A box of radius 1732, which the object fade keeps, `units` ahead of the camera.
    private static func bounds(eye: SIMD3<Float>, units: Float) -> ModelBounds {
        let centre = eye + SIMD3(0, units, 0)
        return ModelBounds(min: centre - 1000, max: centre + 1000)
    }

    private static func cube(
        _ value: SIMD3<Float>, device: any MTLDevice
    ) throws -> any MTLTexture {
        let texture = try #require(device.makeTexture(
            descriptor: .textureCubeDescriptor(
                pixelFormat: .rgba8Unorm_srgb, size: 1, mipmapped: false
            )
        ))
        let bytes = (value * 255).rounded(.toNearestOrAwayFromZero)
        let pixel = [UInt8(bytes.x), UInt8(bytes.y), UInt8(bytes.z), 255]
        for face in 0 ..< 6 {
            unsafe texture.replace(
                region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, slice: face,
                withBytes: pixel, bytesPerRow: 4, bytesPerImage: 4
            )
        }
        return texture
    }

    private static func texture(
        _ value: SIMD3<Float>, topOnly: Bool, usage: TextureUsage, device: any MTLDevice
    ) throws -> any MTLTexture {
        let rows = 64
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: usage == .data ? .rgba8Unorm : .rgba8Unorm_srgb,
            width: 1, height: rows, mipmapped: false
        )
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        let bytes = (value * 255).rounded(.toNearestOrAwayFromZero)
        let pixel = [UInt8(bytes.x), UInt8(bytes.y), UInt8(bytes.z), 255]
        let pixels = (0 ..< rows).flatMap { topOnly && $0 >= rows / 2 ? [0, 0, 0, 255] : pixel }
        unsafe texture.replace(
            region: MTLRegionMake2D(0, 0, 1, rows), mipmapLevel: 0, withBytes: pixels,
            bytesPerRow: 4
        )
        return texture
    }

    /// The largest difference of one channel, in steps of 255.
    static func difference(_ first: SIMD3<Int>, _ second: SIMD3<Int>) -> Int {
        (0 ..< 3).map { abs(first[$0] - second[$0]) }.max() ?? 0
    }
}
