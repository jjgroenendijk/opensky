// Where a shooter stands and faces once its shot leaves, and how far that shot may go
// (docs/skyrim/combat/npc-aim.md#the-time-until-the-shot-leaves).

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct CombatShotStanceTests {
    private static let foe = ReferenceKey.generated(7)
    private static let prey = ReferenceKey.generated(8)
    private static let spell = ReferenceKey.generated(20)

    private let world = FakeCoordinatorWorld()
    private let coordinator: CombatCoordinator

    init() {
        world.actors = [CombatActorObservation(key: Self.foe, feet: .zero)]
        world.calls.spellLaunches[Self.spell] = SpellLaunch(
            origin: SIMD3(0, 0, 90),
            profile: ProjectileProfile(speed: 1000, gravityFactor: 0), blastRadius: 0
        )
        coordinator = CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
    }

    /// The target stands 1000 units to the left of a shooter that faces `yaw` 0.
    private func line(releaseSeconds: Float) -> CombatFireLine {
        var line = CombatFireLine(
            shooter: CombatActorObservation(
                key: Self.foe, feet: .zero, heading: CombatActorObservation.heading(fromYaw: 0)
            ),
            target: MeleeTarget(key: Self.prey, feet: SIMD3(0, 1000, 0)),
            weapon: .spell(Self.spell)
        )
        line.releaseSeconds = releaseSeconds
        return line
    }

    private func yaw(after seconds: Float) -> Float {
        coordinator.loopWorld.combatShotFacing(line(releaseSeconds: seconds)).yaw
    }

    @Test func aShooterTurnsAsFastAsItCanDuringTheRelease() {
        world.calls.turnSpeed = 1
        #expect(abs(yaw(after: 0)) < 1e-4)
        #expect(abs(yaw(after: 0.5) - 0.5) < 1e-4)
        world.calls.turnSpeed = 100
        #expect(abs(yaw(after: 0.5) - .pi / 2) < 1e-3, "no further than its aim")
    }

    /// The facing counts from where the shooter will stand.
    @Test func aWalkingShooterAimsFromItsNextPlace() {
        world.calls.motions[Self.foe] = TargetMotion(velocity: SIMD3(1000, 0, 0))
        let facing = coordinator.loopWorld.combatShotFacing(line(releaseSeconds: 1))
        #expect(abs(facing.toTarget - .pi * 3 / 4) < 1e-3)
    }

    @Test func aRunawayTargetLeavesTheRange() {
        let part = coordinator.loopWorld
        let line = line(releaseSeconds: 0)
        world.playerAttacker = nil
        #expect(part.testCombatShot(line, within: 1100) == .clear(
            aim: SIMD3(0, 1000, line.target.capsule.centreHeight)
        ))
        #expect(part.testCombatShot(line, within: 900) == .outOfRange)
        world.calls.motions[Self.prey] = TargetMotion(velocity: SIMD3(0, 500, 0))
        #expect(part.testCombatShot(line, within: 1100) == .outOfRange)
        world.calls.straightPlace = SIMD3(0, 1050, 0)
        #expect(part.testCombatShot(line, within: 1100) != .outOfRange, "an edge holds it")
    }
}
