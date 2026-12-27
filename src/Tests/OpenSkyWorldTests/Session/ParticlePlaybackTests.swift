// Particle CPU simulation and Metal billboard acceptance on engine values.

import Metal
import MetalKit
import OpenSkyEngineTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyShaderTypes
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct ParticlePlaybackTests {
    @Test func deterministicSimulationUsesCapacityLifetimeAndWeatherWind() {
        let definition = makeDefinition(windStrength: 80)
        var calm = ParticleSimulator(
            definition: definition,
            placementTransform: matrix_identity_float4x4,
            seed: 42
        )
        var windy = calm
        for _ in 0 ..< 30 {
            calm.advance(deltaTime: 0.05, wind: .calm, emissionScale: 1)
            windy.advance(
                deltaTime: 0.05,
                wind: WindState(direction: SIMD2(1, 0), speed: 1, meanderRange: 0),
                emissionScale: 1
            )
        }

        #expect(!calm.particles.isEmpty)
        #expect(calm.particles.count <= definition.maxParticles)
        #expect(calm.particles.map(\.lifetime).allSatisfy { $0 > 0 })
        #expect(windy.particles.map(\.position.y).reduce(0, +)
            > calm.particles.map(\.position.y).reduce(0, +))

        var repeatRun = ParticleSimulator(
            definition: definition,
            placementTransform: matrix_identity_float4x4,
            seed: 42
        )
        for _ in 0 ..< 30 {
            repeatRun.advance(deltaTime: 0.05, wind: .calm, emissionScale: 1)
        }
        #expect(repeatRun.particles == calm.particles)
    }

    /// A moving emitter leaves world-space particles where they were born, as the
    /// opening's camera fog must not ride along with the cart.
    @Test func movingAnEmitterMovesOnlyLocalSpaceParticles() {
        var moved = matrix_identity_float4x4
        moved.columns.3 = SIMD4(500, 0, 0, 1)
        for worldSpace in [true, false] {
            var simulator = ParticleSimulator(
                definition: makeDefinition(windStrength: 0, worldSpace: worldSpace),
                placementTransform: matrix_identity_float4x4,
                seed: 7
            )
            for _ in 0 ..< 10 {
                simulator.advance(deltaTime: 0.05, wind: .calm, emissionScale: 1)
            }
            let before = simulator.particles.map(\.position)
            simulator.move(to: moved)
            let shift = worldSpace ? SIMD3<Float>.zero : SIMD3(500, 0, 0)
            #expect(!before.isEmpty)
            #expect(simulator.particles.map(\.position) == before.map { $0 + shift })
            #expect(simulator.placementTransform == moved)
        }
    }

    /// A colour ramp replaces the emitter's opaque birth colour, so smoke that
    /// peaks at alpha 0.4 never draws opaque.
    @Test func colourRampTintsAndFadesLiveParticles() {
        let ramp = ParticleColourRamp(
            fades: SIMD2(0.1, 0.3), stops: SIMD4(0.1, 0.4, 0.5, 1),
            colours: [SIMD4(1, 1, 1, 0), SIMD4(0.5, 0.5, 0.5, 0.4), SIMD4(1, 1, 1, 0)]
        )
        var simulator = ParticleSimulator(
            definition: makeDefinition(windStrength: 0, extraModifiers: [
                ParticleModifier(name: "Colour", order: 2, active: true, kind: .simpleColour(ramp))
            ]),
            placementTransform: matrix_identity_float4x4,
            seed: 7
        )
        for _ in 0 ..< 20 {
            simulator.advance(deltaTime: 0.05, wind: .calm, emissionScale: 1)
        }
        #expect(!simulator.particles.isEmpty)
        #expect(simulator.particles.allSatisfy { $0.color.w <= 0.4 + 1e-5 })
    }

    @Test func blendClassificationCoversEffectPipelines() throws {
        #expect(ParticleBlendMode(alpha: nil) == .alpha)
        #expect(try blendMode(source: 6, destination: 0) == .additive)
        #expect(try blendMode(source: 0, destination: 0) == .additive)
        #expect(try blendMode(source: 6, destination: 9) == .additive)
        #expect(try blendMode(source: 1, destination: 2) == .multiply)
        #expect(try blendMode(source: 4, destination: 7) == .multiply)
        #expect(try blendMode(source: 4, destination: 1) == .multiply)
        #expect(try blendMode(source: 6, destination: 7) == .alpha)
    }

    @Test(.enabled(if: Self.device != nil))
    @MainActor
    func billboardFramesChangeAtExactSimulationTimes() throws {
        let device = try #require(Self.device)
        let texture = try whiteTexture(device: device)
        let playback = try ParticlePlayback(
            device: device,
            definition: makeDefinition(windStrength: 0),
            placementTransform: matrix_identity_float4x4,
            texture: texture,
            seed: 7
        )
        let scene = RenderScene(instances: [], particles: [playback])
        let camera = SceneCamera(
            eye: SIMD3(-300, 0, 80),
            target: SIMD3(0, 0, 80),
            sunDirection: SIMD3(0, 0, -1),
            sunColor: .one,
            ambientColor: .one
        )
        let view = MTKView(frame: CGRect(x: 0, y: 0, width: 256, height: 256), device: device)
        view.isPaused = true
        let renderer = try Renderer(
            rendering: view,
            scene: scene,
            camera: camera,
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        let first = try pixels(renderer.renderOffscreen(
            width: 256, height: 256, animationTime: 0.5
        ))
        let second = try pixels(renderer.renderOffscreen(
            width: 256, height: 256, animationTime: 1.0
        ))
        #expect(first != second)
        #expect(playback.liveCount > 0)
    }

    /// The view test reads the live particles: the system shows from in front and
    /// is skipped from behind, and a dead system has no bounds at all.
    @Test(.enabled(if: Self.device != nil))
    @MainActor
    func liveBoundsHoldEveryParticleAndCullBehindTheCamera() throws {
        let device = try #require(Self.device)
        let playback = try ParticlePlayback(
            device: device,
            definition: makeDefinition(windStrength: 0),
            placementTransform: matrix_identity_float4x4,
            texture: whiteTexture(device: device),
            seed: 7
        )
        #expect(playback.simulator.bound.sphere == nil)
        for _ in 0 ..< 20 {
            playback.advance(deltaTime: 0.05, wind: .calm, emissionScale: 1)
        }
        let bound = try #require(playback.simulator.bound.sphere)
        for particle in playback.simulator.particles {
            #expect(simd_distance(particle.position, bound.centre) <= bound.radius)
        }
        let projection = MatrixMath.perspective(
            fovYRadians: 1, aspectRatio: 1, nearZ: 1, farZ: 10000
        )
        func frustum(eye: SIMD3<Float>, target: SIMD3<Float>) -> Frustum {
            Frustum(viewProjection: projection * MatrixMath.lookAt(
                eye: eye, target: target, up: SIMD3(0, 0, 1)
            ))
        }
        #expect(playback.isInside(frustum(eye: SIMD3(-500, 0, 0), target: .zero)))
        #expect(!playback.isInside(
            frustum(eye: SIMD3(-500, 0, 0), target: SIMD3(-1000, 0, 0))
        ))
    }

    private static let device: (any MTLDevice)? = {
        guard let device = MTLCreateSystemDefaultDevice(), device.supportsFamily(.metal4)
        else { return nil }
        return device
    }()

    private func makeDefinition(
        windStrength: Float, extraModifiers: [ParticleModifier] = [], worldSpace: Bool = true
    ) -> ParticleSystemDefinition {
        ParticleSystemDefinition(
            name: "Synthetic flame",
            worldTransform: matrix_identity_float4x4,
            worldSpace: worldSpace,
            maxParticles: 32,
            emitters: [ParticleEmitter(
                name: "Flame emitter",
                order: 0,
                active: true,
                speed: 80,
                speedVariation: 8,
                declination: 0,
                declinationVariation: 0.15,
                planarAngle: 0,
                planarAngleVariation: .pi,
                initialColor: SIMD4(1, 0.5, 0.1, 1),
                initialRadius: 45,
                radiusVariation: 4,
                lifeSpan: 1.2,
                lifeSpanVariation: 0.1,
                shape: .sphere(radius: 12)
            )],
            modifiers: [ParticleModifier(
                name: "Wind",
                order: 1,
                active: true,
                kind: .wind(strength: windStrength)
            )] + extraModifiers,
            subtextureOffsets: [],
            shaderPropertyRef: -1,
            alphaPropertyRef: -1,
            effectShader: nil,
            alphaProperty: nil,
            controllers: .steady(births: 7)
        )
    }

    private func blendMode(source: UInt16, destination: UInt16) throws -> ParticleBlendMode {
        let flags = UInt16(1) | source << 1 | destination << 5
        var reader = BinaryReader(NIFFixture.header())
        let header = try NIFHeader(reader: &reader)
        let alpha = try NIFAlphaProperty(
            data: NIFFixture.niAlphaProperty(flags: flags, threshold: 0),
            header: header
        )
        return ParticleBlendMode(alpha: alpha)
    }

    private func whiteTexture(device: any MTLDevice) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: 1,
            height: 1,
            mipmapped: false
        )
        descriptor.usage = .shaderRead
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        var white = SIMD4<UInt8>(repeating: 255)
        unsafe texture.replace(
            region: MTLRegionMake2D(0, 0, 1, 1),
            mipmapLevel: 0,
            withBytes: &white,
            bytesPerRow: 4
        )
        return texture
    }

    @MainActor
    private func pixels(_ texture: any MTLTexture) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: texture.width * texture.height * 4)
        result.withUnsafeMutableBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            unsafe texture.getBytes(
                base,
                bytesPerRow: texture.width * 4,
                from: MTLRegionMake2D(0, 0, texture.width, texture.height),
                mipmapLevel: 0
            )
        }
        return result
    }
}

@MainActor
extension ParticlePlaybackTests {
    /// Any change in a cell builds its systems again. A fire that burns must go on burning, and
    /// a system the cell did not have before starts empty.
    @Test(.enabled(if: Self.device != nil))
    func aRebuiltCellGoesOnWithItsParticles() throws {
        let device = try #require(Self.device)
        func system(seed: UInt64, x: Float = 0) throws -> ParticlePlayback {
            var place = matrix_identity_float4x4
            place.columns.3.x = x
            return try ParticlePlayback(
                device: device, definition: makeDefinition(windStrength: 0),
                placementTransform: place, texture: whiteTexture(device: device), seed: seed
            )
        }
        let (fire, smoke, neighbour) = try (system(seed: 1), system(seed: 2), system(seed: 3))
        let renderer = try Renderer(
            rendering: MTKView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), device: device),
            scene: RenderScene(instances: [], particles: [fire, smoke, neighbour]),
            shaderLibrary: ShaderLibraryFixture.library(device: device)
        )
        for playback in [fire, smoke, neighbour] {
            for _ in 0 ..< 10 {
                playback.advance(deltaTime: 0.05, wind: .calm, emissionScale: 1)
            }
        }
        let burning = fire.simulator.particles
        #expect(!burning.isEmpty)
        let (sameFire, movedSmoke) = try (system(seed: 1), system(seed: 2, x: 500))
        let newFire = try system(seed: 4)
        renderer.scene = RenderScene(
            instances: [], particles: [sameFire, movedSmoke, neighbour, newFire]
        )
        #expect(sameFire.simulator.particles == burning)
        #expect(sameFire.simulator.elapsed == fire.simulator.elapsed)
        #expect(movedSmoke.liveCount == smoke.liveCount)
        #expect(movedSmoke.simulator.placementTransform.columns.3.x == 500)
        #expect(neighbour.liveCount > 0)
        #expect(newFire.liveCount == 0)
    }

    @Test(.enabled(if: Self.device != nil))
    func anAutoplayingSystemTakesTheSequencesAlpha() throws {
        let playback = try ParticlePlayback(
            device: #require(Self.device), definition: makeDefinition(windStrength: 0),
            placementTransform: matrix_identity_float4x4,
            texture: whiteTexture(device: #require(Self.device)), seed: 7
        )
        func alpha() -> Float {
            _ = playback.prepareEffect(slot: 0, pointLightCount: 0, regions: [:])
            return unsafe playback.effectBuffer.contents()
                .load(as: ParticleEffectUniforms.self).baseColor.w
        }
        #expect(alpha() == playback.effect.baseColor.w)
        func track(_ values: [Float]) -> MaterialAnimation.Track {
            MaterialAnimation.Track(
                target: .alpha,
                clock: ControllerClock(
                    cycle: .clamp, frequency: 1, phase: 0, startTime: 0, stopTime: 1
                ),
                times: [0, 1], values: values.map { SIMD3($0, 0, 0) }
            )
        }
        playback.play(AutoplayAlpha(play: track([0, 0.5]), loop: track([0.25, 0.25])))
        #expect(alpha() == 0)
        playback.advance(deltaTime: 0.5, wind: .calm, emissionScale: 1)
        #expect(alpha() == 0.25)
    }
}
