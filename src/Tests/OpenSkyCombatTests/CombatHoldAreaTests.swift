// A HoldPosition package keeps a ranged fighter in its area: walks end at the edge, and a
// fighter outside goes back.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import simd
import Testing

@MainActor
struct CombatHoldAreaTests {
    private typealias Fixture = CombatLoopFixture
    private static let package = FormID(0x10)
    private static let reference = ReferenceKey.generated(9)

    private static func place(
        _ centre: SIMD3<Float>? = .zero, radius: Float = 300, package: FormID = package
    ) -> CombatHoldPlace {
        CombatHoldPlace(
            package: package, centre: centre, radius: radius, reference: reference
        )
    }

    private static func area(_ place: CombatHoldPlace, target: ReferenceKey = .player)
        -> CombatHoldArea
    {
        var area = CombatHoldArea()
        area.advance(by: 0.1, target: target, read: { place }, counts: { true })
        return area
    }

    @Test func aGoalOutsideMovesToTheEdgeOnTheWayThere() {
        var area = Self.area(Self.place())
        #expect(area.heldGoal([200, 0, 0], from: .zero) == [200, 0, 0])
        #expect(area.heldGoal([900, 0, 0], from: [100, 0, 0]) == [300, 0, 0])
        #expect(area.walkGoal(for: [900, 0, 0]) == [300, 0, 0])
        #expect(area.walkGoal(for: [800, 0, 0]) == [800, 0, 0])
        #expect(area.heldGoal([900, 400, 0], from: [500, 400, 0]) == nil, "it misses the area")
        #expect(area.heldGoal([900, 0, 0], from: [310, 0, 0]) == nil, "it leads away")
        #expect(area.heldGoal([900, 0, 0], from: [900, 0, 0]) == nil)
    }

    @Test func theAreaIsAtLeast256AndTheFightersOwnRadiusCounts() {
        var place = Self.place(radius: 128)
        #expect(Self.area(place).sphere?.radius == 256)
        #expect(!Self.area(place).isOutside([271, 0, 0]))
        #expect(Self.area(place).isOutside([272, 0, 0]))
        place.actorRadius = 30
        #expect(!Self.area(place).isOutside([285, 0, 0]))
        #expect(Self.area(place).isOutside([0, 0, 286]), "height counts too")
    }

    @Test func theCentreFollowsItsReferenceUnlessThatIsTheTarget() {
        var area = Self.area(Self.place())
        let next = Self.place([50, 0, 0])
        area.advance(by: 0.1, target: .player, read: { next }, counts: { true })
        #expect(area.sphere?.centre == .zero, "read four times a second")
        area.advance(by: 0.2, target: Self.reference, read: { next }, counts: { true })
        #expect(area.sphere?.centre == .zero)
        area.advance(by: 0.3, target: .player, read: { next }, counts: { true })
        #expect(area.sphere?.centre == [50, 0, 0])
    }

    @Test func aSwitchedOffAreaWaitsForAnotherPackage() {
        var area = Self.area(Self.place())
        area.advance(by: 1, target: .player, read: { Self.place(nil) }, counts: { true })
        #expect(area.sphere == nil, "its reference is gone")
        area.advance(by: 1, target: .player, read: { Self.place() }, counts: { true })
        #expect(area.sphere == nil)
        let other = Self.place(package: FormID(0x11))
        area.advance(by: 1, target: .player, read: { other }, counts: { false })
        #expect(area.sphere == nil, "the fighter does not qualify")
        area.advance(by: 1, target: .player, read: { nil }, counts: { true })
        #expect(area == CombatHoldArea())
    }

    // MARK: - In a fight

    /// A fighter at `feet` that carries a bow or only a sword, held round the origin.
    private static func fight(
        feet: SIMD3<Float>, hand: CombatHandType = .bow, playerAt player: SIMD3<Float>
    ) -> (runtime: CombatLoopRuntime, world: FakeCombatWorld) {
        let (runtime, world) = Fixture.session(feet: feet)
        world.player = MeleeAttacker(key: .player, feet: player, facing: 0)
        let weapon = MeleeWeaponProfile(damage: 7, reach: 1, speed: 1, handType: hand)
        world.weapons[Fixture.opponent] = weapon
        world.carriedWeapons[Fixture.opponent] = [CombatCarriedWeapon(
            item: FormID(0x1002), profile: weapon, flags: [], isEquipped: true
        )]
        world.holdPlaces[Fixture.opponent] = CombatHoldPlace(
            package: package, centre: .zero, radius: 300
        )
        Fixture.engage(runtime, world)
        return (runtime, world)
    }

    @Test func anArcherStopsAtTheEdgeAndASwordsmanRunsOut() throws {
        let player = SIMD3<Float>(5000, 0, 0)
        let (archer, archerWorld) = Self.fight(feet: .zero, playerAt: player)
        Fixture.run(archer, seconds: 1)
        let goal = try #require(archerWorld.moveRequests.last?.point)
        #expect(abs(simd_length(goal) - 300) < 0.1)
        let (_, swordWorld) = {
            let made = Self.fight(feet: .zero, hand: .sword, playerAt: player)
            Fixture.run(made.runtime, seconds: 1)
            return made
        }()
        #expect(try simd_length(#require(swordWorld.moveRequests.last?.point)) > 300)
    }

    @Test func anArcherOutsideWalksBackUntilItIsInside() {
        let (runtime, world) = Self.fight(feet: [600, 0, 0], playerAt: [1900, 0, 0])
        Fixture.run(runtime, seconds: 0.5)
        #expect(world.pathPoints[Fixture.opponent] == .zero)
        #expect(runtime.holdAreas[Fixture.opponent]?.goesBack == true)
        world.actors = [CombatActorObservation(
            key: Fixture.opponent, feet: [250, 0, 0], name: "Opponent"
        )]
        Fixture.run(runtime, seconds: 0.1)
        #expect(runtime.holdAreas[Fixture.opponent]?.goesBack == false)
        #expect(world.stopRequests.contains(Fixture.opponent))
    }

    @Test func anAreaWithNoPathBackDoesNotCount() {
        let (runtime, world) = Self.fight(feet: [600, 0, 0], playerAt: [1900, 0, 0])
        world.movementSucceeds = false
        Fixture.run(runtime, seconds: 0.5)
        #expect(runtime.holdAreas[Fixture.opponent]?.isOff == true)
        runtime.setHostility(.neutral, on: Fixture.opponent)
        Fixture.run(runtime, seconds: 0.1)
        #expect(runtime.holdAreas.isEmpty)
    }
}
