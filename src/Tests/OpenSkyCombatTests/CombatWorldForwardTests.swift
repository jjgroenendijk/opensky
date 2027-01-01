// The loop's world passes the questions of a fighter on to the session's world.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd
import Testing

@MainActor
struct CombatWorldForwardTests {
    private static let foe = ReferenceKey.generated(7)
    private static let far = SIMD3<Float>(100, 0, 0)

    private let world = FakeCoordinatorWorld()
    private let coordinator: CombatCoordinator

    init() {
        world.actors = [CombatActorObservation(key: Self.foe, feet: .zero)]
        coordinator = CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
    }

    private var part: CombatLoopWorldPart {
        coordinator.loopWorld
    }

    @Test func aMoverWithoutANavmeshWalksStraight() {
        #expect(part.walkCombatActor(Self.foe, CombatWalk(to: Self.far)))
        #expect(part.combatStraightWay(from: .zero, to: Self.far, radius: 16) == .free)
        #expect(part.combatFirstReached(of: Self.foe, among: [Self.far]) == nil)
        let search = CombatSpotSearch(leastDistance: 100, target: .zero)
        #expect(part.combatSpot(for: Self.foe, search) { _ in true } == nil)
        #expect(part.combatMovesSideways(Self.foe))
        part.faceCombatWalk(of: Self.foe, on: Self.far)
        #expect(part.combatHalfSide(of: Self.foe) == nil)
        #expect(part.combatPathAhead(of: Self.foe).isEmpty)
        #expect(part.combatSideRunSpeeds(of: Self.foe) == nil)
        #expect(part.combatAttackClips(of: Self.foe, right: .handToHand, left: .handToHand) == nil)
        #expect(part.combatLeftHandIsEmpty(Self.foe))
    }

    @Test func aWorldWithoutDoorsAndWitnessesAnswersEmpty() {
        #expect(part.combatFlight.doors(for: Self.foe).isEmpty)
        #expect(part.combatSearch.doors(for: Self.foe).isEmpty)
        let event = CombatWitnessEvent(.killing, by: .player, on: Self.foe)
        #expect(!part.combatWitnesses.isEvent(event))
    }

    @Test func thePickUpsOfTheSessionAnswerTheLoop() {
        let goal = CombatPickupGoal(CombatWeaponPlace(
            reference: .generated(10), item: FormID(0x800), point: .zero, isOnGround: true
        ))
        let pickups = part.combatPickups
        #expect(!pickups.isThere(goal))
        #expect(pickups.play(goal, by: Self.foe) == .none)
        #expect(pickups.take(goal, by: Self.foe, asTeammate: true) == .gone)
        #expect(pickups.walkLength(of: Self.foe, CombatWalk(to: .zero)) == nil)
    }

    @Test func theMagicOfTheSessionAnswersTheLoop() {
        let magic = part.combatMagic
        world.magicPort.isDark = true
        #expect(magic.isDark(for: Self.foe))
        #expect(
            magic.shoutAim(of: Self.foe, with: .generated(20)) != CombatShoutAim(),
            "the angle is not a number"
        )
        #expect(!magic.canBeDisarmed(Self.foe))
        #expect(!magic.hasShotOnItsWay(to: Self.foe))
        #expect(magic.begin(in: .right, dual: false, by: Self.foe))
        _ = magic.drink(FormID(0x71), by: Self.foe)
    }

    /// The aim meets the middle of a target that stands still, and leads one that runs.
    @Test func theAimLeadsARunningTarget() {
        let spell = ReferenceKey.generated(20)
        let target = MeleeTarget(key: .player, feet: Self.far)
        func aim(_ velocity: SIMD3<Float>) -> SIMD3<Float> {
            world.calls.motions[.player] = TargetMotion(velocity: velocity)
            for _ in 0 ..< 30 {
                part.noteCombatStep(0.05)
            }
            return part.combatMagic.aimPoint(of: CombatFireLine(
                shooter: world.actors[0], target: target,
                weapon: .spell(spell)
            ))
        }
        let still = aim(SIMD3(0, 50, 0))
        #expect(still.y == 0, "a spell that launches nothing has no flight time")
        world.calls.spellLaunches[spell] = SpellLaunch(
            origin: .zero,
            profile: ProjectileProfile(
                speed: 100, gravityFactor: 0, range: 4000, collisionRadius: 2
            ),
            blastRadius: 0
        )
        #expect(aim(SIMD3(0, 50, 0)).y > 0)
        #expect(aim(.zero).y == 0)
    }

    @Test func aBlowOfAConeTouchesNoRuneWithoutMagic() {
        part.touchRunes(RuneTouch(from: .zero, to: Self.far))
        #expect(coordinator.touchOrder(of: .player).contains(Self.foe) == false)
    }

    @Test func aStuckArrowHasNoHostInAWorldWithoutObjects() {
        let part = coordinator.projectileWorld
        let place = PlacedReference.Placement(position: .zero, rotation: .zero)
        #expect(part.arrowHostPart(of: FormID(0x20), near: .zero) == nil)
        #expect(part.arrowHostPose(of: FormID(0x20), part: nil) == nil)
        part.poseStuckArrows([Self.foe: place])
        part.settleStuckArrow(Self.foe, at: place)
        #expect(part.throwArrow(Self.foe, velocity: Self.far) == .thrown)
    }

    /// In third person the shot goes to where the crosshair ray ends.
    @Test func theCrosshairRayGivesThePointInThirdPerson() throws {
        let part = coordinator.projectileWorld
        func shooter(isFirstPerson: Bool) -> ProjectileShooter {
            ProjectileShooter(
                key: .player, origin: SIMD3(0, 0, 5000), aim: SIMD3(1, 0, 0),
                isFirstPerson: isFirstPerson, location: nil
            )
        }
        #expect(part.projectileAimPoint(from: shooter(isFirstPerson: true), pick: nil) == nil)
        let point = try #require(
            part.projectileAimPoint(from: shooter(isFirstPerson: false), pick: nil)
        )
        #expect(point.x > 0)
        #expect(point.z == 5000)
        let pick = ProjectileAimCandidate(
            key: Self.foe, centre: SIMD3(0, 0, 64), halfWidth: 16, radius: 64
        )
        #expect(
            part.projectileAimPoint(from: shooter(isFirstPerson: true), pick: pick) == pick.centre,
            "an empty right hand shoots nothing"
        )
    }

    @Test func theLoopsOwnDefaultsFindNoSpot() {
        let world = FakeCombatWorld()
        let search = CombatSpotSearch(leastDistance: 100, target: .zero)
        #expect(world.combatFirstReached(of: Self.foe, among: [Self.far]) == nil)
        #expect(world.combatSpot(for: Self.foe, search) { _ in true } == nil)
    }
}
