// The trail a strip particle leaves, and the bound a particle system is culled by
// (docs/skyrim/rendering/particles.md).

import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
@testable import OpenSkyRenderCore
@testable import OpenSkyRendering
import simd
import Testing

struct ParticleTrailTests {
    private static func trail(
        through places: [SIMD3<Float>], every step: Float, pointCount: Int
    ) -> ParticleTrail {
        var trail = ParticleTrail(
            start: .init(position: places[0], width: 4),
            limit: ParticleTrail.pointLimit(pointCount: pointCount)
        )
        for place in places.dropFirst() {
            trail.extend(
                to: .init(position: place, width: 4), deltaTime: step,
                life: ParticleTrail.life(pointCount: pointCount)
            )
        }
        return trail
    }

    @Test func theNewestPointWaitsForTheOneBeforeItToAge() {
        let step: Float = 1 / 128
        let places = (0 ..< 5).map { SIMD3(Float($0), 0, 0) }
        let trail = Self.trail(through: places, every: step, pointCount: 60)
        // A point waits two steps here: 2 steps are 1/64 s, still below 1/60 s.
        #expect(trail.points.map(\.position.x) == [0, 2, 4])
    }

    @Test func theOldestEndSlidesAlongItsSegment() {
        // A life of 1 s, and a point every 0.75 s.
        var trail = Self.trail(
            through: [.zero, [3, 0, 0], [6, 0, 0]], every: 0.75, pointCount: 60
        )
        #expect(trail.points.map { ($0.position.x * 100).rounded() } == [200, 300, 600])
        #expect(trail.mostPoints == 3)
        trail.shrink(deltaTime: 0.5, life: 1)
        #expect(trail.isCut)
        #expect(trail.points.map { ($0.position.x * 100).rounded() } == [400, 600])
        trail.shrink(deltaTime: 0.6, life: 1)
        #expect(trail.points.isEmpty)
    }

    @Test func aTrailKeepsAtMostThreePointsMoreThanItsCount() {
        let places = (0 ..< 9).map { SIMD3(Float($0), 0, 0) }
        var trail = ParticleTrail(
            start: .init(position: .zero, width: 1), limit: ParticleTrail.pointLimit(pointCount: 1)
        )
        for place in places {
            trail.extend(to: .init(position: place, width: 1), deltaTime: 0.02, life: 10)
        }
        #expect(trail.points.map(\.position.x) == [5, 6, 7, 8])
        // The buffer has room for every piece of a full trail, in both ribbons.
        #expect(trail.instances.count == ParticleTrail.instanceLimit(pointCount: 1))
    }

    @Test func theRibbonsCrossAndTurnWithTheTrail() throws {
        let trail = Self.trail(
            through: [.zero, [0, 1, 0], [1, 1, 0]], every: 0.1, pointCount: 60
        )
        let sides = trail.sides
        #expect(sides.count == 3)
        // Up x +Y points to -X, and that side x +Y points down.
        #expect(simd_distance(sides[0].first, [-1, 0, 0]) < 1e-5)
        #expect(simd_distance(sides[0].second, [0, 0, -1]) < 1e-5)
        #expect(sides[1] == sides[0])
        let half = Float(0.5).squareRoot()
        #expect(simd_distance(sides[2].first, [-half, half, 0]) < 1e-5)
        #expect(simd_distance(sides[2].second, [0, 0, -1]) < 1e-5)

        let instances = trail.instances
        #expect(instances.count == 6)
        #expect(instances.map(\.uvRect.x) == [0, 0.5, 1, 0, 0.5, 1])
        #expect(instances.map(\.uvRect.w) == [0, 0, 1, 0, 0, 1], "each ribbon ends by itself")
        #expect(instances.allSatisfy { $0.positionSize.w == 4 })
        let point = try #require(trail.points.first)
        #expect(ParticleTrail(start: point, limit: 4).instances.isEmpty)
        #expect(ParticleTrail(start: point, limit: 4).sides.isEmpty)
    }

    @Test func aStraightDownTrailAndAStopKeepUnitSides() {
        let trail = Self.trail(
            through: [.zero, .zero, [0, 0, -1], [0, 0, 1]], every: 0.1, pointCount: 60
        )
        for side in trail.sides {
            #expect(abs(simd_length(side.first) - 1) < 1e-4)
            #expect(abs(simd_length(side.second) - 1) < 1e-4)
        }
    }

    /// A particle keeps its trail after its death, and leaves with it.
    @Test func aStripParticleGoesWhenItsTrailIsGone() {
        var simulator = ParticleSimulator(
            definition: Self.definition(strip: true, capacity: 1),
            placementTransform: matrix_identity_float4x4, seed: 3
        )
        func step(_ count: Int) {
            for _ in 0 ..< count {
                simulator.advance(deltaTime: 0.05, wind: .calm, emissionScale: 1)
            }
        }
        step(4)
        #expect(simulator.particles.count == 1)
        #expect(simulator.particles[0].trail?.isCut == false)
        var moved = matrix_identity_float4x4
        moved.columns.3.x = 100
        let before = simulator.particles[0].trail?.points.first?.position.x ?? 0
        simulator.move(to: moved)
        #expect(simulator.particles[0].trail?.points.first?.position.x == before + 100)
        while simulator.particles[0].trail?.isCut == false {
            step(1)
        }
        #expect(simulator.particles.count == 1)
        step(6)
        #expect(simulator.particles.allSatisfy { $0.trail?.isCut == false })
    }

    @Test func theBoundIsMeasuredInParts() {
        #expect(ParticleBound.partCount(skip: 3, live: 49, capacity: 200) == 1)
        #expect(ParticleBound.partCount(skip: 3, live: 120, capacity: 200) == 3)
        #expect(ParticleBound.partCount(skip: 2, live: 120, capacity: 200) == 2)
        #expect(ParticleBound.partCount(skip: 0, live: 120, capacity: 200) == 1)
        #expect(ParticleBound.partCount(skip: .max, live: 120, capacity: 60) == 2)

        let particles = (0 ..< 60).map { index in
            SimulatedParticle(
                position: SIMD3(index.isMultiple(of: 2) ? 0 : 10, 0, 0), velocity: .zero,
                initialColor: .one, color: .one, initialRadius: 1, radius: 1, age: 0,
                lifetime: 1, atlasIndex: 0
            )
        }
        let modifiers = [ParticleModifier(
            name: nil, order: 0, active: true, kind: .boundUpdate(skip: 2)
        )]
        var bound = ParticleBound()
        #expect(bound.sphere == nil)
        bound.measure(particles, modifiers: modifiers, capacity: 60)
        #expect(bound.sphere?.centre == SIMD3(10, 0, 0), "one half, the odd ones")
        bound.measure(particles, modifiers: modifiers, capacity: 60)
        #expect(bound.sphere?.centre == SIMD3(5, 0, 0))
        #expect(bound.sphere.map { abs($0.radius - SIMD3<Float>(6, 1, 1).length) < 1e-4 } == true)
        bound.measure([], modifiers: modifiers, capacity: 60)
        #expect(bound.sphere == nil)
    }

    @Test func aSphereIsOutsideWhenOnePlaneHasItWhollyBehind() {
        let frustum = Frustum(viewProjection: MatrixMath.perspective(
            fovYRadians: .pi / 2, aspectRatio: 1, nearZ: 1, farZ: 100
        ) * MatrixMath.lookAt(eye: .zero, target: [1, 0, 0], up: [0, 0, 1]))
        #expect(frustum.intersects(centre: [50, 0, 0], radius: 1))
        #expect(frustum.intersects(centre: [-3, 0, 0], radius: 5))
        #expect(!frustum.intersects(centre: [-5, 0, 0], radius: 3))
        #expect(!frustum.intersects(centre: [105, 0, 0], radius: 3))
    }

    private static func definition(strip: Bool, capacity: Int) -> ParticleSystemDefinition {
        var definition = ParticleSystemDefinition(
            name: "Trail",
            worldTransform: matrix_identity_float4x4,
            worldSpace: false,
            maxParticles: capacity,
            emitters: [ParticleEmitter(
                name: "Trail", order: 0, active: true, speed: 50, speedVariation: 0,
                declination: 0, declinationVariation: 0, planarAngle: 0, planarAngleVariation: 0,
                initialColor: .one, initialRadius: 1, radiusVariation: 0,
                lifeSpan: 0.5, lifeSpanVariation: 0, shape: .sphere(radius: 0)
            )],
            modifiers: [], subtextureOffsets: [], shaderPropertyRef: -1, alphaPropertyRef: -1,
            effectShader: nil, alphaProperty: nil, controllers: .steady(births: 6)
        )
        definition.isStrip = strip
        definition.trailPointCount = 12
        return definition
    }
}

extension SIMD3<Float> {
    fileprivate var length: Float {
        simd_length(self)
    }
}
