// The reach check of a drawn attack: the distances of the Nord bandit in
// docs/skyrim/combat/attack-reach.md, and how the runtime uses the check.

import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import simd
import Testing

@MainActor
struct AttackReachCheckTests {
    private static let normal = AttackClipReach(hitSeconds: 0.367, hasNoTravel: true)
    private static let forward = AttackClipReach(
        hitSeconds: 0.733, hitOffset: SIMD3(0, 263.4, 0), endOffset: SIMD3(0, 484.5, 0)
    )
    private static let backward = AttackClipReach(hitSeconds: 1, hitOffset: SIMD3(0, -86.5, 0))
    private static let run: Float = 370

    /// The bandit stands at the origin and looks along +x at its target.
    private static func reaches(
        _ clip: AttackClipReach, from distance: Float, own: Float = 0, target: Float = 0
    ) -> Bool {
        let check = AttackReachCheck(
            attacker: .init(feet: .zero, velocity: SIMD3(own, 0, 0), height: 128),
            target: .init(
                feet: SIMD3(distance, 0, 0), velocity: SIMD3(target, 0, 0), height: 128
            ),
            heading: 0, reach: 141, radii: 28
        )
        var attack = RaceAttack.Properties()
        attack.strikeAngle = 35
        return check.strike(of: clip, weaponSpeed: 1).map { check.reaches($0, with: attack) }
            ?? false
    }

    @Test func theBanditStartsAnAttackFromTheDistancesOfItsPage() {
        #expect(Self.reaches(Self.normal, from: 169))
        #expect(!Self.reaches(Self.normal, from: 169.1))
        #expect(Self.reaches(Self.normal, from: 290, own: Self.run))
        #expect(!Self.reaches(Self.normal, from: 291, own: Self.run))
        #expect(Self.reaches(Self.forward, from: 418))
        #expect(!Self.reaches(Self.forward, from: 419))
        #expect(!Self.reaches(Self.forward, from: 90), "the attack ends past its target")
        #expect(Self.reaches(Self.backward, from: 68))
        #expect(!Self.reaches(Self.backward, from: 69))
        #expect(Self.reaches(Self.normal, from: 33, target: Self.run))
        #expect(!Self.reaches(Self.normal, from: 34, target: Self.run))
        #expect(Self.reaches(Self.normal, from: 154, own: Self.run, target: Self.run))
        #expect(Self.reaches(Self.forward, from: 147, target: Self.run))
        #expect(!Self.reaches(Self.forward, from: 148, target: Self.run))
    }

    @Test func anAttackWithoutAHitFrameIsNoCandidate() {
        #expect(!Self.reaches(AttackClipReach(hitSeconds: 0), from: 50))
    }

    /// A player who does not move away counts for half the time.
    @Test func aPlayerThatComesCloserIsMetHalfWay() {
        var check = AttackReachCheck(
            attacker: .init(feet: .zero, height: 128),
            target: .init(feet: SIMD3(300, 0, 0), velocity: SIMD3(-200, 0, 0), height: 128),
            heading: 0, reach: 141, radii: 28
        )
        let clip = AttackClipReach(hitSeconds: 0.5, hasNoTravel: true)
        #expect(check.strike(of: clip, weaponSpeed: 1)?.targetPlace.x == nil)
        check.target.feet.x = 260
        #expect(check.strike(of: clip, weaponSpeed: 1)?.targetPlace.x == 160)
        check.targetIsPlayer = true
        #expect(check.strike(of: clip, weaponSpeed: 1)?.targetPlace.x == 210)
        check.target.velocity.x = 200
        check.target.feet.x = 100
        #expect(check.strike(of: clip, weaponSpeed: 2)?.targetPlace.x == 150)
    }

    @Test func theFreeLengthFollowsTheTravel() {
        #expect(AttackReachCheck.neededFreeLength(32) == 0)
        #expect(AttackReachCheck.neededFreeLength(144) == 64)
        #expect(AttackReachCheck.neededFreeLength(256) == 128)
        #expect(abs(AttackReachCheck.neededFreeLength(263.4) - 135.4) < 0.001)
    }

    @Test func heightCountsOnlyBetweenBodiesThatStandApart() {
        let near = CombatFlatDistance.between(
            .zero, height: 128, and: SIMD3(30, 0, 60), height: 128
        )
        #expect(near == 30)
        let apart = CombatFlatDistance.between(
            .zero, height: 128, and: SIMD3(30, 0, 64), height: 128
        )
        #expect(apart > 70)
    }

    // MARK: - The runtime

    private static let opponent = CombatLoopFixture.opponent

    private static func session(
        _ clip: AttackClipReach, event: String = "attackStart"
    ) -> (CombatLoopRuntime, FakeCombatWorld) {
        let (runtime, world) = CombatLoopFixture.session()
        world.styles[opponent] = .neutral
        var data = RaceAttack.Properties()
        data.attackChance = 1
        data.strikeAngle = 180
        world.raceAttacks[opponent] = [RaceAttack(properties: data, event: event)]
        world.attackClips[opponent] = [event.lowercased(): clip]
        CombatLoopFixture.engage(runtime, world)
        return (runtime, world)
    }

    @Test func aFighterSwingsWhenItsAttackReaches() {
        let (runtime, world) = Self.session(AttackClipReach(hitSeconds: 0.4))
        CombatLoopFixture.run(runtime, seconds: 10)
        let swings = world.clips.filter { $0.clip == .attack }
        #expect(!swings.isEmpty)
    }

    @Test func aFighterDoesNotStartAnAttackThatMisses() {
        let (runtime, world) = Self.session(
            AttackClipReach(hitSeconds: 0.4, hitOffset: SIMD3(0, -400, 0))
        )
        CombatLoopFixture.run(runtime, seconds: 10)
        #expect((runtime.attackUses[Self.opponent] ?? [:]).isEmpty)
        #expect(world.clips.allSatisfy { $0.clip != .attack })
        #expect(runtime.behaviors[Self.opponent]?.phase.isMeleeAttack == false)
    }

    @Test func aWallBetweenThemStopsTheAttack() {
        let (runtime, world) = Self.session(AttackClipReach(hitSeconds: 0.4))
        world.lineIsOpen = { _, _ in false }
        CombatLoopFixture.run(runtime, seconds: 5)
        #expect((runtime.attackUses[Self.opponent] ?? [:]).isEmpty)
    }
}
