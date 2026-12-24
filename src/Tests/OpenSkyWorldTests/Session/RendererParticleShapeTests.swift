// The shapes of a particle system that are no squares: the trails of a strip system, and
// the meshes of a placed mesh system (docs/skyrim/rendering/particles.md). Skips without
// Metal 4.

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct RendererParticleShapeTests {
    private static let canvas = OffscreenCanvas(width: 256, height: 256, shaders: .packageFixture)
    private static let trailPoints = 60

    /// One particle at a time, which flies along +Y through the middle of the view.
    private static func definition(strip: Bool) -> ParticleSystemDefinition {
        var definition = ParticleSystemDefinition(
            name: "Shapes",
            worldTransform: matrix_identity_float4x4,
            worldSpace: true,
            maxParticles: 1,
            emitters: [ParticleEmitter(
                name: "Shapes", order: 0, active: true, speed: 100, speedVariation: 0,
                declination: .pi / 2, declinationVariation: 0, planarAngle: .pi / 2,
                planarAngleVariation: 0, initialColor: .one, initialRadius: 20,
                radiusVariation: 0, lifeSpan: 5, lifeSpanVariation: 0, shape: .sphere(radius: 0)
            )],
            modifiers: [], subtextureOffsets: [], shaderPropertyRef: -1, alphaPropertyRef: -1,
            effectShader: nil, alphaProperty: nil, controllers: ParticleControllerSet()
        )
        definition.isStrip = strip
        definition.trailPointCount = trailPoints
        return definition
    }

    private static func playback(
        strip: Bool, mesh: RenderModel? = nil
    ) throws -> ParticlePlayback {
        let device = try canvas.resources().device
        return try ParticlePlayback(
            device: device, definition: definition(strip: strip),
            placementTransform: matrix_identity_float4x4,
            texture: OffscreenRendererFixture.solidTexture(device: device), seed: 7,
            meshModel: mesh
        )
    }

    private static func renderer(_ playback: ParticlePlayback) throws -> Renderer {
        let (device, library) = try canvas.resources()
        return try OffscreenRendererFixture.makeRenderer(
            device: device, width: canvas.width, height: canvas.height,
            scene: RenderScene(instances: [], particles: [playback]),
            camera: SceneCamera(
                eye: SIMD3(-200, 30, 0), target: SIMD3(0, 30, 0), sunDirection: SIMD3(1, 0, 0),
                sunColor: .one, ambientColor: .one
            ),
            shaderLibrary: library
        )
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aTrailDrawsWhereItsParticleHasBeen() throws {
        let playback = try Self.playback(strip: true)
        let renderer = try Self.renderer(playback)
        let withTrail = try Self.canvas.render(renderer)
        let trail = try #require(playback.simulator.particles.first?.trail)
        #expect(trail.points.count > 4)
        #expect(playback.prepareBuffer(slot: 0).count == trail.points.count * 2)
        renderer.particlesEnabled = false
        let empty = try Self.canvas.render(renderer)
        // The vertical ribbon shows its whole width along the flight.
        #expect(OffscreenRendererFixture.changedPixels(withTrail, empty) > 500)
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aPlacedMeshSystemDrawsItsMeshes() throws {
        let device = try Self.canvas.resources().device
        let card = Mesh(
            name: "Rock", transform: matrix_identity_float4x4,
            positions: [[0, -1, -1], [0, 1, -1], [0, 1, 1], [0, -1, 1]],
            normals: Array(repeating: SIMD3(-1, 0, 0), count: 4), tangents: [], bitangents: [],
            uvs: [[0, 0], [1, 0], [1, 1], [0, 1]], colors: [],
            indices: [0, 1, 2, 0, 2, 3, 0, 2, 1, 0, 3, 2], materialSlot: 0
        )
        let texture = try OffscreenRendererFixture.solidTexture(device: device)
        let model = try RenderModel(
            device: device,
            model: Model(meshes: [card], materials: [.fallback], skippedShapeCount: 0)
        ) { _, _ in texture }
        let renderer = try Self.renderer(Self.playback(strip: false, mesh: model))
        let empty = try Self.canvas.render(renderer)
        #expect(renderer.scene.meshParticlePlacements.count == 1)
        try renderer.setEffectPlacements(renderer.scene.meshParticlePlacements)
        let drawn = try Self.canvas.render(renderer)
        #expect(OffscreenRendererFixture.changedPixels(drawn, empty) > 100)
    }
}
