// The steps that change the groups of a running fight: a traitor, a stopped alarm, and what the
// state reads show (docs/skyrim/combat/groups.md).

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPerceptionInterface
import simd
import Testing

@MainActor
struct CombatGroupStepsTests {
    private typealias Fixture = CombatLoopFixture
    private static let foe = Fixture.opponent
    private static let friend = Fixture.second
    private static let loyal = ReferenceKey.generated(3)

    /// The player and two teammates fight one foe.
    private static func party() throws -> (runtime: CombatLoopRuntime, world: FakeCombatWorld) {
        let (runtime, world) = Fixture.session()
        world.actors += [friend, loyal].map {
            CombatActorObservation(key: $0, feet: SIMD3(0, 200, 0), name: "Friend")
        }
        world.teammates = [friend, loyal]
        let id = runtime.groups.start(.player, against: foe)
        runtime.groups.join(friend, to: id)
        runtime.groups.join(loyal, to: id)
        return (runtime, world)
    }

    /// Teammates never fight the player without anger; the mark of the player's blows is that.
    @Test func aMemberThatTurnsOnThePlayerSplitsTheGroup() throws {
        let (runtime, world) = try Self.party()
        let steps = try #require(runtime.groupSteps)
        #expect(!steps.startFight(Self.friend, against: .player, cause: .hit))
        #expect(runtime.groups.id(of: Self.friend) == runtime.groups.id(of: .player))

        world.hostility[Self.friend] = .hostile
        #expect(steps.startFight(Self.friend, against: .player, cause: .hit))
        #expect(runtime.groups.targets(of: Self.friend) == [.player])
        #expect(runtime.groups.targets(of: .player) == [Self.foe, Self.friend])
        #expect(runtime.groups.id(of: Self.friend) != runtime.groups.id(of: .player))
        #expect(runtime.groups.id(of: Self.loyal) == runtime.groups.id(of: .player))
        #expect(runtime.fighters(against: .player) == [Self.friend])
        #expect(world.groups.copies.count == 1, "the new group knows what the old one knew")
    }

    /// Someone who would join a foe's side, unless it also helps whom the foe fights.
    @Test func aBystanderThatHelpsAFoeIsItsHelper() {
        let (runtime, world) = Fixture.session()
        let helper = Self.friend
        world.actors.append(CombatActorObservation(
            key: helper, feet: SIMD3(0, 200, 0), name: "Helper"
        ))
        #expect(runtime.foeHelpers().isEmpty)
        _ = runtime.groups.start(.player, against: Self.foe)
        #expect(runtime.foeHelpers()[.player]?.contains(helper) != true)
        world.assistPairs = [CombatFoePair(observer: helper, target: Self.foe)]
        #expect(runtime.foeHelpers()[.player]?.contains(helper) == true)
        #expect(runtime.foeHelpers()[Self.foe]?.contains(helper) != true)
        world.assistPairs.insert(CombatFoePair(observer: helper, target: .player))
        #expect(runtime.foeHelpers()[.player]?.contains(helper) != true)
    }

    /// A persistent member stays in its fight in a cell that unloads, and another one leaves.
    @Test func onlyAPersistentMemberStaysWhenItsCellUnloads() throws {
        let (runtime, world) = try Self.party()
        world.groups.staying = [Self.friend]
        world.actors.removeAll { $0.key == Self.friend || $0.key == Self.loyal }
        runtime.driveBehaviors(world: world)
        #expect(runtime.groups.targets(of: Self.friend) == [Self.foe])
        #expect(runtime.groups.id(of: Self.loyal) == nil)
        world.groups.staying = []
        runtime.driveBehaviors(world: world)
        #expect(runtime.groups.id(of: Self.friend) == nil)
    }

    @Test func aStoppedAlarmTakesTheActorOffEveryList() throws {
        let (runtime, world) = try Self.party()
        defer { withExtendedLifetime(world) {} }
        runtime.stopCombatAlarm(Self.foe)
        #expect(runtime.groups.targets(of: .player).isEmpty)
    }

    @Test func aStoppedAlarmOfThePlayerStopsItsTeammates() throws {
        let (runtime, world) = try Self.party()
        defer { withExtendedLifetime(world) {} }
        runtime.stopCombatAlarm(.player)
        #expect(runtime.groups.isEmpty)
    }

    /// The player is listed again at each step, which must change nothing.
    @Test func aListedFoeStaysListedOnce() throws {
        let (runtime, world) = try Self.party()
        defer { withExtendedLifetime(world) {} }
        let steps = try #require(runtime.groupSteps)
        steps.listForPlayer(Self.foe)
        #expect(runtime.groups.targets(of: .player) == [Self.foe])
        steps.listForPlayer(.generated(99))
        #expect(runtime.groups.targets(of: .player) == [Self.foe], "nobody by that key lives")
    }

    @Test func theReadShowsTheSearchOfAGroup() throws {
        let (runtime, world) = Fixture.session(feet: .zero)
        world.player = MeleeAttacker(key: .player, feet: [9000, 0, 0], facing: 0)
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 0.1)
        #expect(runtime.groupReadouts.first?.search == nil)
        var record = CombatTargetRecord()
        record.phase = .lost
        record.lastKnown = SIMD3(2000, 0, 0)
        record.lastKnownAge = 1
        record.wasSeen = true
        world.groups.records[.player] = record
        world.stopCombatMovement(of: Self.foe)
        Fixture.run(runtime, seconds: 0.1)
        let readout = try #require(runtime.groupReadouts.first)
        #expect(readout.members == [Self.foe])
        #expect(readout.targets == [.player])
        let search = try #require(readout.search)
        #expect(search.points.map(\.place) == [SIMD3(2000, 0, 0)])
        #expect(search.tasks[Self.foe] != nil)
    }

    @Test func theReadShowsTheMagicInEachPlace() {
        var magic = CombatFighterMagic()
        #expect(magic.readout(of: Self.foe).isEmpty)
        let bolt = CombatMagicFixture.bolt()
        var set = CombatHeldSet()
        set.spells = [.right: bolt.spell]
        _ = magic.take([bolt], holding: set)
        let rows = magic.readout(of: Self.foe)
        #expect(rows.map(\.place) == ["right"])
        #expect(rows.first?.spell == bolt.spell)
        #expect(rows.first?.use == "attack")
        #expect(rows.first?.isCasting == false)
    }
}
