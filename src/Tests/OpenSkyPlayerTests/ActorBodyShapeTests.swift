// Which parts of an actor's collision shape and step height grow with its full scale.

import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

struct ActorBodyShapeTests {
    private static let human = SIMD3<Float>(22, 14, 64)

    /// A High Elf man of 1.08 keeps the human capsule, and so does an adult placed at 2.
    @Test(arguments: [1.08, 2] as [Float])
    func anAdultNeverGrows(scale: Float) {
        let shape = ActorBodyShape(halfExtents: Self.human, sizing: .person, scale: scale)
        #expect(shape.capsule.radius == 18)
        #expect(shape.capsule.height == 128)
        #expect(shape.stepHeight == 31)
        #expect(shape.scale == scale)
    }

    @Test func aChildIsOnlyShorter() {
        let shape = ActorBodyShape(halfExtents: Self.human, sizing: .child, scale: 0.7)
        #expect(shape.capsule.radius == 18)
        #expect(abs(shape.capsule.height - 89.6) < 0.001)
        #expect(shape.stepHeight == 31)
    }

    /// The male Vampire Lord: a bound of (22, 14, 72.5) at 1.08.
    @Test func aCreatureGrowsInEveryDirection() {
        let shape = ActorBodyShape(
            halfExtents: SIMD3(22, 14, 72.5), sizing: .creature, scale: 1.08
        )
        #expect(abs(shape.capsule.radius - 19.44) < 0.001)
        #expect(abs(shape.capsule.height - 156.6) < 0.001)
        #expect(abs(shape.stepHeight - 33.48) < 0.001)
        #expect(shape.longBody == nil)
    }

    /// The horse: the end spheres and the step probe grow together.
    @Test func aLongCreatureStepsAtItsProbe() throws {
        let bound = SIMD3<Float>(31.82, 103.29, 84.52)
        let shape = ActorBodyShape(halfExtents: bound, sizing: .creature, scale: 1.1)
        let long = try #require(shape.longBody)
        #expect(long == LongBodyShape(halfExtents: bound, scale: 1.1))
        #expect(shape.capsule == long.measures)
        #expect(shape.stepHeight == long.stepProbeHeight)
        let base = PlayerMovementConfiguration.synthetic
        #expect(shape.configuration(from: base).stepHeight.source.contains("long body"))
    }

    /// A skeleton without a bound yet, or a broken scale, gives the human capsule.
    @Test func withoutABoundTheHumanCapsuleStands() {
        let shape = ActorBodyShape(halfExtents: nil, sizing: .creature, scale: .nan)
        #expect(shape.capsule == .standard)
        #expect(shape.stepHeight == 31)
        #expect(shape.scale == 1)
    }

    /// A Nord of 1.03 keeps the step height but jumps 78.3 units instead of 76.
    @Test func theJumpFollowsTheScaleOfAPersonToo() {
        let base = PlayerMovementConfiguration.synthetic
        let tall = ActorBodyShape(halfExtents: Self.human, sizing: .person, scale: 1.03)
            .configuration(from: base)
        #expect(tall.stepHeight.value == 31)
        let ratio = tall.jumpTakeoffSpeed.value / base.jumpTakeoffSpeed.value
        #expect(abs(ratio * ratio - 1.03) < 1e-4)
    }

    @Test func theKeywordAndTheRaceFlagPickTheSizing() {
        #expect(ActorBodySizing(isPerson: true, isChildRace: false) == .person)
        #expect(ActorBodySizing(isPerson: true, isChildRace: true) == .child)
        #expect(ActorBodySizing(isPerson: false, isChildRace: true) == .creature)
    }

    /// A new body changes the shape under the player, not where the player stands.
    @Test func aResizedWalkerKeepsItsFeet() {
        var walker = WalkController(cameraPosition: SIMD3(10, 20, 200))
        let feet = walker.feetPosition
        let shape = ActorBodyShape(
            halfExtents: SIMD3(22, 14, 72.5), sizing: .creature, scale: 1.08
        )
        walker.resize(to: shape, from: .synthetic)
        #expect(walker.feetPosition == feet)
        #expect(walker.capsule == shape.capsule)
        #expect(walker.configuration.stepHeight.value == shape.stepHeight)
    }
}
