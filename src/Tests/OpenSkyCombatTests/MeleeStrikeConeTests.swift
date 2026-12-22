// The melee cone and reach, and which actors a player's swing hits. Rules:
// docs/skyrim/combat/attack-data.md, "The hit cone".

@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyPhysics
import simd
import Testing

@MainActor
struct MeleeStrikeConeTests {
    private static func body(_ index: UInt64, _ feet: SIMD3<Float>, radius: Float = 10)
        -> MeleeTarget
    {
        var target = MeleeTarget(key: .generated(index), feet: feet)
        target.bodyRadius = radius
        return target
    }

    /// A body `degrees` to the left of +X, at `distance` from centre to centre.
    private static func body(
        _ index: UInt64, degrees: Float, distance: Float
    ) -> MeleeTarget {
        let yaw = degrees * .pi / 180
        return body(index, SIMD3(cosf(yaw), sinf(yaw), 0) * distance)
    }

    private static func cone(
        _ attack: RaceAttack.Properties = .init(), reach: Float = 100
    ) -> MeleeStrikeCone {
        MeleeStrikeCone(attacker: body(0, .zero), heading: 0, attack: attack, reach: reach)
    }

    @Test func theDefaultConeIsThirtyFiveDegreesToEachSide() {
        #expect(Self.cone().contains(Self.body(1, degrees: 34, distance: 80)))
        #expect(!Self.cone().contains(Self.body(1, degrees: 36, distance: 80)))
        #expect(Self.cone().contains(Self.body(1, degrees: 69, distance: 80), widening: 2))
    }

    @Test func theAttackAngleTurnsTheCone() {
        var attack = RaceAttack.Properties()
        attack.attackAngle = 40
        #expect(Self.cone(attack).contains(Self.body(1, degrees: 70, distance: 80)))
        #expect(!Self.cone(attack).contains(Self.body(1, degrees: -10, distance: 80)))
    }

    @Test func aDeadTargetDoublesTheCone() {
        var target = Self.body(1, degrees: 60, distance: 80)
        #expect(!Self.cone().contains(target))
        target.isDead = true
        #expect(Self.cone().contains(target))
    }

    /// Reach 100 and two radii of 10: the centres may be 120 apart.
    @Test func theReachIsBetweenTheBodies() {
        #expect(Self.cone().contains(Self.body(1, degrees: 0, distance: 119)))
        #expect(!Self.cone().contains(Self.body(1, degrees: 0, distance: 121)))
    }

    /// 100 along the ground and 80 up is 128 in 3D. A fighter measures its own target flat.
    @Test func aFighterMeasuresAHigherCombatTargetFlat() {
        let target = Self.body(1, SIMD3(100, 0, 80))
        #expect(!Self.cone().contains(target))
        #expect(Self.cone().contains(target, isCombatTarget: true))
        // 40 up is below the 48 units, so the test stays 3D: 119 flat is 125.5.
        #expect(!Self.cone().contains(Self.body(1, SIMD3(119, 0, 40)), isCombatTarget: true))
    }

    /// 119 along the ground and 40 up is 125.5 in 3D, past the reach of 120.
    @Test func twoSwimmersAreMeasuredFlat() {
        var swimmer = Self.body(0, .zero)
        swimmer.isSwimming = true
        let cone = MeleeStrikeCone(attacker: swimmer, heading: 0, attack: .init(), reach: 100)
        var target = Self.body(1, SIMD3(119, 0, 40))
        #expect(!cone.contains(target))
        target.isSwimming = true
        #expect(cone.contains(target))
        #expect(!Self.cone().contains(target))
        // The bodies must overlap in height.
        var deep = Self.body(1, SIMD3(60, 0, -400))
        deep.isSwimming = true
        #expect(!cone.contains(deep))
    }

    @Test func aSwingHitsTheSmallestAngleNotTheNearest() {
        let world = FakeMeleeWorld()
        world.targets = [
            Self.body(1, degrees: 20, distance: 60), Self.body(2, degrees: 5, distance: 110)
        ]
        let runtime = MeleeCombatRuntimeTests.runtime(world: world, damage: 10)
        MeleeCombatRuntimeTests.drawAndSwing(runtime)
        #expect(world.damage == [.generated(2): 10])
    }

    @Test func aWallShieldsATarget() {
        let world = FakeMeleeWorld()
        world.targets = [Self.body(1, degrees: 0, distance: 80)]
        world.shielded = [.generated(1)]
        let runtime = MeleeCombatRuntimeTests.runtime(world: world, damage: 10)
        MeleeCombatRuntimeTests.drawAndSwing(runtime)
        #expect(world.damage.isEmpty)
    }

    /// The others stand within 70 degrees and come first; the main target comes last.
    @Test func aSweepAttackHitsTwiceTheConeAndItsMainTargetLast() {
        let world = FakeMeleeWorld()
        world.sweeps = true
        world.targets = [
            Self.body(1, degrees: 0, distance: 80), Self.body(2, degrees: 60, distance: 80),
            Self.body(3, degrees: -60, distance: 80), Self.body(4, degrees: 90, distance: 80)
        ]
        let runtime = MeleeCombatRuntimeTests.runtime(world: world, damage: 10)
        MeleeCombatRuntimeTests.drawAndSwing(runtime)
        #expect(runtime.trace.map(\.target) == [.generated(2), .generated(3), .generated(1)])
    }
}
