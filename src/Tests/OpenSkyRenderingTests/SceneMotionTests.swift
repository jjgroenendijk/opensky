// What the scene writes into its motion vectors, and what the ambient occlusion covers
// (docs/skyrim/rendering/temporal-aa.md#motion-vectors,
// docs/skyrim/rendering/ambient-occlusion.md#what-the-occlusion-covers). Needs Metal 4.

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyTagsTesting
import simd
import Testing

@Suite(
    .tags(.gpu), .unlessPlanSkips(.gpu), .enabled(if: OffscreenRendererFixture.hasMetal4Device)
)
@MainActor
struct SceneMotionTests {
    private static let size = 128
    private static let reference: UInt32 = 0x300
    private static let camera = SceneCamera(
        eye: SIMD3(0, -600, 250), target: SIMD3(0, 0, 60),
        sunDirection: DemoScene.sunDirection, sunColor: DemoScene.sunColor,
        ambientColor: DemoScene.ambientColor
    )
    /// On the ground, right where the block meets it.
    private static let crease = SIMD3<Float>(80, -104, 0)

    private let device: any MTLDevice

    init() throws {
        device = try #require(OffscreenRendererFixture.device)
    }

    // MARK: - Motion

    /// The morph makes the face half as wide again, so its drawn surface lies in front of the
    /// plain mesh.
    @Test func aMorphedFaceMovesWithItsActor() throws {
        let face = try model(Self.skinnedBox(), material: .fallback)
        let mesh = try #require(face.meshes.first)
        let morph = try FaceMorphBuffer(device: device, simulating: mesh)
        morph.setPositionDeltas(Self.skinnedBox().positions.map { SIMD3($0.x, $0.y, 0) / 2 })
        let renderer = try makeRenderer([RenderPlacement(
            model: face, transform: matrix_identity_float4x4,
            bounds: ModelBounds(min: SIMD3(repeating: -200), max: SIMD3(repeating: 200)),
            referenceFormID: Self.reference, faceMorphs: [ObjectIdentifier(mesh): morph],
            layer: .actors
        )])
        renderer.postEffects.ambientOcclusion = true
        func place(at offset: Float) {
            renderer.frameInput.instancePoses.scriptedPoses = [
                Self.reference: MatrixMath.translation(SIMD3(offset, 0, 0))
            ]
        }
        let steps = [{ place(at: 0) }, { place(at: 20) }]
        let motion = try motion(of: renderer, after: steps)
        let centre = try pixel(SIMD3(20, -60, 60))
        #expect(motion[centre].x < -0.01, "motion \(motion[centre])")
        #expect(abs(motion[0].x) < 1e-3, "the still background moved by \(motion[0])")
    }

    @Test func theArmsHaveTheirOwnMotion() throws {
        let renderer = try makeRenderer(room())
        // An effect that reads motion after the arms are drawn.
        renderer.postEffects.indirectLight = true
        let arms = try model(Self.armsBox, material: .fallback)
        let steps = [Float(0), 2].map { offset in
            { Self.hold(arms, in: renderer, offset: offset) }
        }
        let motion = try motion(of: renderer, after: steps)
        let centre = Self.size / 2 * Self.size + Self.size / 2
        #expect(motion[centre].x < -0.005, "motion \(motion[centre])")
        let still = try motion[pixel(Self.crease)]
        #expect(simd_length(still) < 1e-3, "the still ground moved by \(still)")
    }

    // MARK: - Occlusion

    @Test func theOcclusionLeavesABlendedSurfaceAlone() throws {
        let panel = try model(
            DemoScene.panelMesh(halfWidth: 40, height: 130), material: Self.blended
        )
        let place = MatrixMath.translation(SIMD3(0, -350, 60))
        let scene = try room() + [RenderPlacement(
            model: panel, transform: place, castsShadows: false
        )]
        let plain = try frame(scene, occlusion: false)
        let dark = try frame(scene, occlusion: true)
        let onPanel = try pixel(SIMD3(0, -350, 125))
        #expect(Self.difference(plain, dark, at: onPanel) <= 2)
        #expect(try Self.largestDifference(plain, dark, around: pixel(Self.crease)) >= 5)
    }

    @Test func theOcclusionAndTheArmsLeaveEachOtherAlone() throws {
        let arms = try model(Self.armsBox, material: .fallback)
        let plain = try frame(room(), occlusion: false, arms: arms)
        let dark = try frame(room(), occlusion: true, arms: arms)
        let noArms = try frame(room(), occlusion: true)
        let centre = Self.size / 2 * Self.size + Self.size / 2
        let ground = try pixel(Self.crease)
        #expect(Self.difference(noArms, dark, at: centre) > 8, "the arms are not in view")
        #expect(Self.difference(plain, dark, at: centre) <= 2)
        #expect(Self.largestDifference(plain, dark, around: ground) >= 5)
        #expect(Self.largestDifference(noArms, dark, around: ground) <= 2)
    }

    // MARK: - Scene

    private static let armsBox = DemoScene.boxMesh(halfWidth: 4, halfDepth: 4, height: 8)

    private static var blended: Material {
        Material(
            diffuseTexture: nil, normalTexture: nil, uvOffset: .zero, uvScale: SIMD2(1, 1),
            alpha: 1, glossiness: 80, specularColor: SIMD3(1, 1, 1), specularStrength: 1,
            doubleSided: true, alphaBlend: true, alphaTestThreshold: nil
        )
    }

    private static func skinnedBox() -> Mesh {
        let box = DemoScene.boxMesh(halfWidth: 40, halfDepth: 40, height: 120)
        let count = box.positions.count
        return Mesh(
            name: "face", transform: box.transform, positions: box.positions,
            normals: box.normals, tangents: [], bitangents: [], uvs: box.uvs, colors: [],
            indices: box.indices, materialSlot: 0,
            skinning: MeshSkinning(
                weights: Array(repeating: SIMD4(1, 0, 0, 0), count: count),
                boneIndices: Array(repeating: .zero, count: count),
                bindPoseMatrices: [matrix_identity_float4x4], boneNames: ["Bone"],
                skinToBoneMatrices: [matrix_identity_float4x4]
            )
        )
    }

    /// Ground with a block on it.
    private func room() throws -> [RenderPlacement] {
        try [
            DemoScene.planeMesh(halfSize: 2000, uvRepeat: 1),
            DemoScene.boxMesh(halfWidth: 200, halfDepth: 100, height: 200)
        ].map {
            try RenderPlacement(
                model: model($0, material: .fallback), transform: matrix_identity_float4x4
            )
        }
    }

    private func model(_ mesh: Mesh, material: Material) throws -> RenderModel {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm_srgb, width: 1, height: 1, mipmapped: false
        )
        descriptor.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        unsafe texture.replace(
            region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0,
            withBytes: [UInt8]([200, 200, 200, 255]), bytesPerRow: 4
        )
        return try RenderModel(
            device: device,
            model: Model(meshes: [mesh], materials: [material], skippedShapeCount: 0)
        ) { _, _ in texture }
    }

    private func makeRenderer(_ placements: [RenderPlacement]) throws -> Renderer {
        try OffscreenRendererFixture.makeRenderer(
            device: device, width: Self.size, height: Self.size,
            scene: RenderScene(instances: placements), camera: Self.camera,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
    }

    /// Holds the model in the middle of the view, `offset` units to the right.
    private static func hold(_ arms: RenderModel, in renderer: Renderer, offset: Float) {
        let view = renderer.frameInput.view
        let place = view.position + view.forward * 60 + SIMD3(offset, 0, -4)
        renderer.frameInput.rigs = RenderRigs(
            body: nil,
            arms: HeldRig(render: RenderScene(instances: [RenderPlacement(
                model: arms, transform: MatrixMath.translation(place)
            )])),
            visibility: .resolve(mode: .walk, hasBody: false, hasArms: true)
        )
    }

    private func frame(
        _ placements: [RenderPlacement], occlusion: Bool, arms: RenderModel? = nil
    ) throws -> [UInt8] {
        let renderer = try makeRenderer(placements)
        renderer.postEffects.ambientOcclusion = occlusion
        if let arms { Self.hold(arms, in: renderer, offset: 0) }
        return try OffscreenRendererFixture.render(
            renderer, width: Self.size, height: Self.size
        )
    }

    // MARK: - Reading

    private func pixel(_ world: SIMD3<Float>) throws -> Int {
        let place = try #require(OffscreenRendererFixture.project(
            world, camera: Self.camera, width: Self.size, height: Self.size
        ))
        return place.y * Self.size + place.x
    }

    private static func difference(_ lhs: [UInt8], _ rhs: [UInt8], at pixel: Int) -> Int {
        (0 ..< 3).map { abs(Int(lhs[pixel * 4 + $0]) - Int(rhs[pixel * 4 + $0])) }.max() ?? 0
    }

    /// The largest difference in the 7 by 7 pixels around one.
    private static func largestDifference(
        _ lhs: [UInt8], _ rhs: [UInt8], around pixel: Int
    ) -> Int {
        (-3 ... 3).flatMap { row in
            (-3 ... 3).map { difference(lhs, rhs, at: pixel + row * size + $0) }
        }.max() ?? 0
    }

    /// Draws one frame after each step and reads the last frame's motion vectors.
    private func motion(
        of renderer: Renderer, after steps: [() -> Void]
    ) throws -> [SIMD2<Float>] {
        for step in steps {
            step()
            _ = try renderer.renderOffscreen(
                width: Self.size, height: Self.size, animationTime: 1
            )
        }
        let source = try #require(renderer.motion.ownTarget)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: source.pixelFormat, width: Self.size, height: Self.size,
            mipmapped: false
        )
        descriptor.storageMode = .shared
        let copy = try #require(device.makeTexture(descriptor: descriptor))
        let residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        residency.addAllocations([source, copy])
        residency.commit()
        try ImageFlarePassTests.submit(device: device, residency: residency) { encoder in
            encoder.copy(sourceTexture: source, destinationTexture: copy)
        }
        var texels = [SIMD2<Float16>](repeating: .zero, count: Self.size * Self.size)
        unsafe copy.getBytes(
            &texels, bytesPerRow: Self.size * 4,
            from: MTLRegionMake2D(0, 0, Self.size, Self.size), mipmapLevel: 0
        )
        return texels.map { SIMD2(Float($0.x), Float($0.y)) }
    }
}

@MainActor
private final class HeldRig: RenderRig {
    let render: RenderScene

    init(render: RenderScene) {
        self.render = render
    }

    func publishAnimation(enabled _: Bool) -> Int {
        0
    }
}
