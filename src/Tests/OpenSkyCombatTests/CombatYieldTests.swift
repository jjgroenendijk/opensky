// The player puts the weapons away in a fight (docs/skyrim/combat/groups.md#yielding).

@testable import OpenSkyCombat
import OpenSkyCombatFixtures
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import Testing

@MainActor
struct CombatYieldTests {
    private typealias Fixture = CombatLoopFixture
    private static let foe = Fixture.opponent
    private static let other = Fixture.second

    private static func session() -> (runtime: CombatLoopRuntime, world: FakeCombatWorld) {
        let (runtime, world) = Fixture.session()
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 0.1)
        return (runtime, world)
    }

    private static func fights(_ runtime: CombatLoopRuntime, _ key: ReferenceKey) -> Bool {
        runtime.groups.targets(of: key).contains(.player)
    }

    @Test func aGroupThatAcceptsStopsAndTheNearestMemberSpeaks() {
        let (runtime, world) = Self.session()
        defer { withExtendedLifetime(world) {} }
        #expect(Self.fights(runtime, Self.foe))
        runtime.noteReadyOrder(draws: false)
        #expect(!Self.fights(runtime, Self.foe))
        #expect(world.peace.lines == [Self.foe])
        #expect(world.peace.forgiven == [[Self.foe]])
        #expect(world.peace.calmed == 1)
    }

    @Test func oneMemberThatRefusesKeepsItsGroupInTheFight() {
        let (runtime, world) = Self.session()
        world.peace.refusing = [Self.foe]
        runtime.noteReadyOrder(draws: false)
        #expect(Self.fights(runtime, Self.foe))
        #expect(world.peace.lines.isEmpty)
        #expect(world.peace.forgiven.isEmpty)
        #expect(world.peace.calmed == 1)
        // A refusal starts no wait, so the next yield is asked again.
        world.peace.refusing = []
        runtime.noteReadyOrder(draws: false)
        #expect(!Self.fights(runtime, Self.foe))
    }

    @Test func afterAnAcceptedYieldTheNextOneWaits() {
        let (runtime, world) = Self.session()
        runtime.noteReadyOrder(draws: false)
        _ = runtime.startCombat(Self.foe, with: .player)
        runtime.noteReadyOrder(draws: false)
        #expect(world.peace.calmed == 1)
        #expect(Self.fights(runtime, Self.foe))
        runtime.forgetYield()
        runtime.noteReadyOrder(draws: false)
        #expect(!Self.fights(runtime, Self.foe))
    }

    @Test func aSurrenderStopsOnlyTheGuards() {
        let (runtime, world) = Self.session()
        world.actors.append(
            CombatActorObservation(key: Self.other, feet: Fixture.closeFeet, name: "Bandit")
        )
        _ = runtime.startCombat(Self.other, with: .player)
        world.guards = [Self.foe]
        world.peace.isSought = true
        runtime.noteReadyOrder(draws: false)
        #expect(world.peace.surrenders == [[Self.foe]])
        #expect(!Self.fights(runtime, Self.foe))
        #expect(Self.fights(runtime, Self.other))
        #expect(world.peace.calmed == 0)
        #expect(runtime.acceptedYieldAt == nil)
    }

    @Test func aPlayerInJailOrOutOfAFightYieldsToNobody() {
        let (runtime, world) = Self.session()
        world.peace.mayYield = false
        runtime.noteReadyOrder(draws: false)
        #expect(Self.fights(runtime, Self.foe))
        #expect(world.peace.calmed == 0)
        runtime.noteReadyOrder(draws: true)
        #expect(world.peace.resumed == 1)
    }

    @Test func puttingTheWeaponsAwayIsNotedOnceAsTheOrderStarts() {
        let world = FakeMeleeWorld()
        let melee = MeleeCombatRuntimeTests.runtime(world: world, damage: 10)
        melee.requestWeaponToggle()
        melee.acceptFrame(MeleeIntent())
        #expect(melee.readyOrder == true)
        melee.reset()
        #expect(melee.readyOrder == nil)
    }

    /// A friend that is no teammate keeps its own quarrel, and fights on by itself.
    @Test func aBitterFriendFightsOnAlone() {
        let (runtime, world) = Self.session()
        let friend = Self.other
        world.actors.append(
            CombatActorObservation(key: friend, feet: Fixture.closeFeet, name: "Hired Hand")
        )
        let id = runtime.groups.start(.player, against: Self.foe)
        runtime.groups.join(friend, to: id)
        world.peace.bitter = [friend]
        runtime.noteReadyOrder(draws: false)
        #expect(!Self.fights(runtime, Self.foe))
        #expect(runtime.groups.targets(of: friend) == [Self.foe])
        #expect(runtime.groups.id(of: friend) != runtime.groups.id(of: .player))
    }
}
