// A living actor's fall into water (docs/skyrim/world/walk-mode.md#other-water-reactions).

import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd
import Testing

struct ActorSplashTests {
    private static let water = WaterImpactSettings.vanilla
    /// One Havok unit a second in game units a second.
    private static let havok = WaterImpacts.havokScale

    private static func sample(
        z: Float, airborne: Bool = true, radius: Float = 60, walksOnWater: Bool = false
    ) -> ActorWaterSample {
        ActorWaterSample(
            key: .generated(3), feet: SIMD3(10, 20, z), waterHeight: 0,
            body: ActorSplashBody(
                height: 128, boundRadius: radius, isAirborne: airborne, walksOnWater: walksOnWater
            )
        )
    }

    /// Falls from 300 units above the water and lands `depth` under it, a frame of 0.1 s each.
    private static func fall(
        into depth: Float, radius: Float = 60, airborne: Bool = true, walksOnWater: Bool = false
    ) -> [ActorSplash] {
        var tracker = ActorSplashTracker()
        var splashes: [ActorSplash] = []
        for z in [Float(300), 250, 200, 150, 100, 50, 10, -depth] {
            splashes += tracker.update(
                [sample(z: z, airborne: airborne, radius: radius, walksOnWater: walksOnWater)],
                deltaTime: 0.1, settings: water
            )
        }
        return splashes
    }

    /// The example on the walk mode page: a falling NPC of radius 60 splashes once, heavy, with
    /// the humanoid volume from its fall speed.
    @Test func anActorThatFallsIntoWaterSplashesOnceBySize() throws {
        let splashes = Self.fall(into: 30)
        #expect(splashes.count == 1)
        let splash = try #require(splashes.first)
        #expect(splash.weight == .heavy)
        #expect(splash.scale == 1)
        #expect(splash.surface == SIMD3(10, 20, 0))
        #expect(splash.feet == SIMD3(10, 20, -30))
        // 400 units a second is about 5.7 Havok units a second.
        let speed = Float(400) / Self.havok
        #expect(abs(splash.humanoidVolume - pow(0.02 * speed, 3)) < 1e-5)
    }

    /// The size picks the sound and the particle scale; at 5 or less no sound, scale 1.
    @Test func theBoundRadiusPicksTheSplash() {
        #expect(Self.fall(into: 30, radius: 25).first?.weight == .medium)
        #expect(Self.fall(into: 30, radius: 25).first?.scale == 0.75)
        #expect(Self.fall(into: 30, radius: 8).first?.weight == .light)
        #expect(Self.fall(into: 30, radius: 8).first?.scale == 0.4)
        #expect(Self.fall(into: 30, radius: 5).first?.weight == .silent)
        #expect(Self.fall(into: 30, radius: 5).first?.scale == 1)
    }

    /// Wading in on the ground, landing too deep, or walking on water makes no splash.
    @Test func wadingDivingDeepAndWaterWalkingDoNotSplash() {
        #expect(Self.fall(into: 30, airborne: false).isEmpty)
        #expect(Self.fall(into: 100).isEmpty)
        #expect(Self.fall(into: 30, walksOnWater: true).isEmpty)
    }

    /// A slow drop, or a short hop under 0.5 s in the air, makes no splash.
    @Test func aSlowOrShortFallDoesNotSplash() {
        var slow = ActorSplashTracker()
        var splashes: [ActorSplash] = []
        for frame in 0 ... 12 {
            let z = 3 - Float(frame) * 0.5
            splashes += slow.update([Self.sample(z: z)], deltaTime: 0.1, settings: Self.water)
        }
        #expect(splashes.isEmpty)
        var hop = ActorSplashTracker()
        for z in [Float(60), 10, -30] {
            splashes += hop.update([Self.sample(z: z)], deltaTime: 0.2, settings: Self.water)
        }
        #expect(splashes.isEmpty)
    }

    /// The actor must dry before it splashes again; staying wet splashes once.
    @Test func anActorSplashesAgainOnlyAfterItDried() {
        var tracker = ActorSplashTracker()
        var count = 0
        for z in [
            Float(300),
            250,
            200,
            150,
            100,
            50,
            10,
            -30,
            -60,
            -30,
            300,
            250,
            200,
            150,
            100,
            50,
            -30
        ] {
            count += tracker.update([Self.sample(z: z)], deltaTime: 0.1, settings: Self.water).count
        }
        #expect(count == 2)
    }

    /// The runtime hands an actor's splash to the world and logs it.
    @MainActor
    @Test func theRuntimeShowsAnActorSplash() {
        let world = FakeImpulseWorld()
        world.splashBodies[.player] = ActorSplashBody(
            height: 128,
            boundRadius: 64,
            isAirborne: true
        )
        let runtime = ImpulseRuntime(world: world)
        for z in [Float(300), 250, 200, 150, 100, 50, 10, -30] {
            world.actors = [MeleeTarget(key: .player, feet: SIMD3(0, 0, z))]
            runtime.advance(deltaTime: 0.1)
        }
        #expect(world.actorSplashes.count == 1)
        #expect(world.splashes.isEmpty)
        #expect(runtime.splashCount == 1)
        #expect(runtime.events.contains { if case .actorSplash = $0 { true } else { false } })
    }
}
