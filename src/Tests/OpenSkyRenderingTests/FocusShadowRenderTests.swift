// An actor's own sharp shadow map, drawn offscreen: it shows a shadow too shallow for the
// cascades, and only on the actor it belongs to
// (docs/skyrim/rendering/shadows.md#the-actors-own-map). Needs Metal 4.

import Metal
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct FocusShadowRenderTests {
    private static let canvas = OffscreenCanvas(width: 480, height: 360, shaders: .packageFixture)
    /// The lid's shadow falls about 1.7 units past its edge at x 20.
    private static let onOwner = SIMD3<Float>(20.8, -20, 0)
    private static let onNeighbour = SIMD3<Float>(20.8, 20, 0)
    private static let camera = SceneCamera(
        eye: SIMD3(70, 0, 40), target: SIMD3(21, 0, 0),
        sunDirection: simd_normalize(SIMD3(0.5, 0, -0.866)),
        sunColor: SIMD3(repeating: 0.8), ambientColor: SIMD3(repeating: 0.1)
    )

    /// Two actors, each a flat slab. The first also holds a thin lid 2.5 units above both slabs.
    private static func scene(device: any MTLDevice) throws -> RenderScene {
        let texture = try OffscreenRendererFixture.solidTexture(device: device)
        func place(
            half: SIMD2<Float>, height: Float, at offset: SIMD3<Float>, owner: UInt32
        ) throws -> RenderPlacement {
            let source = Model(
                meshes: [DemoScene.boxMesh(
                    halfWidth: half.x, halfDepth: half.y, height: height
                )],
                materials: [.fallback], skippedShapeCount: 0
            )
            let transform = MatrixMath.translation(offset)
            return try RenderPlacement(
                model: RenderModel(device: device, model: source) { _, _ in texture },
                transform: transform,
                bounds: #require(ModelBounds.containing(model: source)).transformed(by: transform),
                referenceFormID: owner, layer: .actors, owner: owner
            )
        }
        return try RenderScene(instances: [
            place(half: SIMD2(40, 20), height: 1, at: SIMD3(0, -20, -1), owner: 1),
            place(half: SIMD2(20, 40), height: 0.5, at: SIMD3(0, 0, 2.5), owner: 1),
            place(half: SIMD2(40, 20), height: 1, at: SIMD3(0, 20, -1), owner: 2)
        ], sky: SkyParameters())
    }

    /// The green of both points, with `count` focus shadows.
    private static func shades(count: Int) throws -> (owner: Int, neighbour: Int) {
        let (device, library) = try canvas.resources()
        let renderer = try OffscreenRendererFixture.makeRenderer(
            device: device, width: canvas.width, height: canvas.height,
            scene: scene(device: device), camera: camera, shaderLibrary: library
        )
        renderer.focusShadowCount = count
        let pixels = try canvas.render(renderer)
        func shade(_ point: SIMD3<Float>) throws -> Int {
            let pixel = try #require(OffscreenRendererFixture.project(
                point, camera: camera, width: canvas.width, height: canvas.height
            ))
            return Int(pixels[(pixel.y * canvas.width + pixel.x) * 4 + 1])
        }
        return try (shade(onOwner), shade(onNeighbour))
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aShallowShadowFallsOnItsOwnActorOnly() throws {
        let cascades = try Self.shades(count: 0)
        #expect(abs(cascades.owner - cascades.neighbour) < 4)

        let focused = try Self.shades(count: 2)
        #expect(focused.owner < cascades.owner - 30)
        #expect(abs(focused.neighbour - cascades.neighbour) < 4)
    }

    @Test func anActorWithoutAMapReadsNone() {
        var frame = FocusShadowFrame()
        frame.owners = [7, 9]
        #expect(frame.slot(of: 9) == 2)
        #expect(frame.slot(of: 8) == 0)
        #expect(frame.slot(of: 0) == 0)
    }
}
