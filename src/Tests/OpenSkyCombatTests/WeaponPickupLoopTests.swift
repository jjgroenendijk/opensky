// A fighter walks to a better weapon, puts its own away, and takes it
// (docs/skyrim/combat/weapon-pickup.md#the-walk-and-the-pick-up).

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import simd
import Testing

@MainActor
private final class FakePickups: CombatPickupWorld {
    var places: [CombatFoundWeapon] = []
    var gone: Set<ReferenceKey> = []
    var clip = CombatPickupClip.playing(takesAt: 1, seconds: 2)
    var result = CombatPickupTake.taken
    var allowed = true
    private(set) var reaches: [Float] = []
    private(set) var plays: [FormID] = []
    private(set) var takes: [FormID] = []

    func mayPickUp(_: ReferenceKey) -> Bool {
        allowed
    }

    func walkLength(of _: ReferenceKey, _: CombatWalk) -> Float? {
        100
    }

    func isThere(_ goal: CombatPickupGoal) -> Bool {
        !gone.contains(goal.reference)
    }

    func play(_ goal: CombatPickupGoal, by _: ReferenceKey) -> CombatPickupClip {
        plays.append(goal.item)
        return clip
    }

    func take(
        _ goal: CombatPickupGoal, by _: ReferenceKey, asTeammate _: Bool
    ) -> CombatPickupTake {
        takes.append(goal.item)
        return result
    }

    func found(
        by _: CombatActorObservation, within reach: Float, against _: ReferenceKey
    ) -> [CombatFoundWeapon] {
        reaches.append(reach)
        return places.filter { !gone.contains($0.place.reference) }
    }
}

@MainActor
struct WeaponPickupLoopTests {
    private typealias Fixture = CombatLoopFixture
    private static let dagger = FormID(0x1001)
    private static let bow = FormID(0x1002)
    private static let arrows = FormID(0x1003)
    private static let bowKey = ReferenceKey.generated(50)
    private static let arrowKey = ReferenceKey.generated(51)
    private static let feet = SIMD3<Float>(1500, 0, 0)

    private static func carried(_ item: FormID, damage: Float, _ type: CombatHandType)
        -> CombatCarriedWeapon
    {
        CombatCarriedWeapon(
            item: item,
            profile: MeleeWeaponProfile(damage: damage, reach: 1, speed: 1, handType: type),
            flags: [], isEquipped: true
        )
    }

    private struct Session {
        let runtime: CombatLoopRuntime
        let world: FakeCombatWorld
        let pickups: FakePickups
    }

    /// A fighter with a weak dagger, 1,500 from the player, and a strong bow beside it.
    private func session(withArrows: Bool = false) -> Session {
        let (runtime, world) = Fixture.session(feet: Self.feet)
        let dagger = Self.carried(Self.dagger, damage: 1, .dagger)
        world.carriedWeapons[Fixture.opponent] = [dagger]
        world.weapons[Fixture.opponent] = dagger.profile
        var place = CombatWeaponPlace(
            reference: Self.bowKey, item: Self.bow, point: Self.feet + SIMD3(10, 0, 0),
            isOnGround: true
        )
        if withArrows {
            place.arrows = CombatWeaponPlace.Arrows(
                reference: Self.arrowKey, item: Self.arrows,
                point: Self.feet + SIMD3(20, 0, 0), radius: 0
            )
        }
        let pickups = FakePickups()
        pickups.places = [CombatFoundWeapon(
            place: place, gear: .weapon(Self.carried(Self.bow, damage: 100, .bow))
        )]
        world.combatPickups = pickups
        Fixture.engage(runtime, world)
        return Session(runtime: runtime, world: world, pickups: pickups)
    }

    @Test func aFighterTakesTheBetterWeaponOnceThenRests() {
        let fight = session()
        defer { withExtendedLifetime(fight) {} }
        let (runtime, pickups) = (fight.runtime, fight.pickups)
        Fixture.run(runtime, seconds: 10)
        #expect(pickups.plays == [Self.bow])
        #expect(pickups.takes == [Self.bow])
        #expect(pickups.reaches.count == 1)
        #expect(runtime.pickedUpItem(by: Fixture.opponent) == nil)
    }

    @Test func theArrowsOfABowComeNext() {
        let fight = session(withArrows: true)
        defer { withExtendedLifetime(fight) {} }
        let (runtime, pickups) = (fight.runtime, fight.pickups)
        Fixture.run(runtime, seconds: 14)
        #expect(pickups.takes == [Self.bow, Self.arrows])
    }

    @Test func aRefusedTakeLeavesTheArrowsAndStillRests() {
        let fight = session(withArrows: true)
        defer { withExtendedLifetime(fight) {} }
        let (runtime, pickups) = (fight.runtime, fight.pickups)
        pickups.result = .refused
        Fixture.run(runtime, seconds: 14)
        #expect(pickups.takes == [Self.bow])
        #expect(pickups.reaches.count == 1)
    }

    @Test func aWeaponThatGoesAwayEndsThePickUpBeforeTheClip() {
        let fight = session()
        defer { withExtendedLifetime(fight) {} }
        let (runtime, pickups) = (fight.runtime, fight.pickups)
        var steps = 0
        while runtime.pickedUpItem(by: Fixture.opponent) == nil, steps < 600 {
            Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)
            steps += 1
        }
        #expect(runtime.pickedUpItem(by: Fixture.opponent)?.item == Self.bow)
        pickups.gone = [Self.bowKey]
        Fixture.run(runtime, seconds: 4)
        #expect(pickups.takes.isEmpty)
        #expect(runtime.pickedUpItem(by: Fixture.opponent) == nil)
    }

    @Test func aRaceThatTakesNothingNeverSearches() {
        let fight = session()
        defer { withExtendedLifetime(fight) {} }
        let (runtime, pickups) = (fight.runtime, fight.pickups)
        pickups.allowed = false
        Fixture.run(runtime, seconds: 8)
        #expect(pickups.reaches.isEmpty)
    }

    @Test func aDisarmedFighterLooksFarHalfASecondLater() {
        let fight = session()
        defer { withExtendedLifetime(fight) {} }
        let (runtime, pickups) = (fight.runtime, fight.pickups)
        pickups.places = []
        Fixture.run(runtime, seconds: 3)
        #expect(pickups.reaches == [768])
        runtime.noteDisarm(of: Fixture.opponent)
        Fixture.run(runtime, seconds: 0.4)
        #expect(pickups.reaches.count == 1)
        Fixture.run(runtime, seconds: 0.2)
        #expect(pickups.reaches == [768, 2048])
    }

    @Test func aFighterWalksToAWeaponThatLiesFurtherAway() {
        let fight = session()
        defer { withExtendedLifetime(fight) {} }
        let (runtime, world, pickups) = (fight.runtime, fight.world, fight.pickups)
        let far = Self.feet + SIMD3<Float>(400, 0, 0)
        pickups.places = [CombatFoundWeapon(
            place: CombatWeaponPlace(
                reference: Self.bowKey, item: Self.bow, point: far, isOnGround: true
            ),
            gear: .weapon(Self.carried(Self.bow, damage: 100, .bow))
        )]
        var steps = 0
        while runtime.pickedUpItem(by: Fixture.opponent) == nil, steps < 600 {
            Fixture.run(runtime, seconds: CombatLoopRuntime.fixedStepSeconds)
            steps += 1
        }
        Fixture.run(runtime, seconds: 0.1)
        #expect(runtime.pickedUpItem(by: Fixture.opponent)?.stage == "walk")
        world.actors[0] = CombatActorObservation(key: Fixture.opponent, feet: far)
        Fixture.run(runtime, seconds: 4)
        #expect(pickups.takes == [Self.bow])
    }
}
