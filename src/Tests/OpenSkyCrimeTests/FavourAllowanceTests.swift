// A friend's faction lets the player take an item up to the friend's allowance
// without theft (UESP "Skyrim:Disposition", Relationship Rank).

@testable import OpenSkyCrime
import OpenSkyCrimeFixtures
@testable import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyWorldState
import Testing

@MainActor
struct FavourAllowanceTests {
    private static let family = CrimeFixture.key(CrimeFixture.Factions.shopkeepers)
    private static let friend = CrimeFixture.key(CrimeFixture.Actors.resident)
    private static let stranger = CrimeFixture.key(CrimeFixture.Actors.shopkeeper)
    private static let cheap = FormID(0xA01)
    private static let dear = FormID(0xA02)

    /// Answers one faction-owned reference and two item values.
    private final class World: CrimeWorld {
        var owner: ReferenceOwner?
        var allowance: Int32?

        func crimeOwner(of _: ReferenceKey) -> ReferenceOwner? {
            owner
        }

        func crimeOwner(of _: ItemOwner) -> ReferenceOwner? {
            nil
        }

        func ownOwner(of _: ReferenceKey) -> ItemOwner? {
            nil
        }

        func crimeFaction(in _: CellSceneLocation?) -> ReferenceKey? {
            nil
        }

        func crimeCell(of _: ReferenceKey) -> CellSceneLocation? {
            nil
        }

        func crimeItemValue(of item: FormID) -> Int64 {
            item == FavourAllowanceTests.cheap ? 25 : 26
        }

        func crimeActor(_: ReferenceKey) -> CrimeActor {
            .player
        }

        func favourAllowance(in _: ReferenceKey) -> Int32? {
            allowance
        }

        func letsPickpocketGo(_: ReferenceKey) -> Bool {
            false
        }
    }

    private static func gold(_ state: ActorRelationshipState, member: Bool = true) -> Int32? {
        FavourAllowance.gold(
            in: family,
            playerRelationships: state,
            memberships: { key in
                key == friend && member
                    ? CrimeFixture.state([(CrimeFixture.Factions.shopkeepers, 0)]) : nil
            },
            settings: .vanilla
        )
    }

    @Test func aWorldWithNoFavourTestLetsNoCrimePass() {
        let event = CrimeEvent(kind: .trespass, perpetrator: .player)
        #expect(!World().ignoresCrime(event, witness: .player))
    }

    @Test func eachRankHasItsSettingAndAnAcquaintanceNone() {
        let settings = CrimeSettings.vanilla
        #expect(settings.favourAllowance(forRank: 0) == nil)
        #expect(settings.favourAllowance(forRank: 1) == 25)
        #expect(settings.favourAllowance(forRank: 2) == 50)
        #expect(settings.favourAllowance(forRank: 3) == 100)
        #expect(settings.favourAllowance(forRank: 4) == 500)
        #expect(settings.favourAllowance(forRank: 9) == 500)
    }

    /// The new rank replaces the old one, and the stored first rank stays.
    @Test func aHigherRankRaisesTheAllowance() {
        let state = ActorRelationshipState()
            .setting(0, toward: Self.friend)
            .setting(1, toward: Self.friend)
            .setting(3, toward: Self.friend)
        #expect(state.rank(toward: Self.friend) == 3)
        #expect(state.firstFriendRank(toward: Self.friend) == 1)
        #expect(Self.gold(state) == 100)
    }

    @Test func theLowestFriendlyRankDecides() {
        let state = ActorRelationshipState()
            .setting(4, toward: Self.friend)
            .setting(1, toward: Self.stranger)
            .setting(-2, toward: .generated(3))
        let gold = FavourAllowance.gold(
            in: Self.family, playerRelationships: state,
            memberships: { _ in CrimeFixture.state([(CrimeFixture.Factions.shopkeepers, 0)]) },
            settings: .vanilla
        )
        #expect(gold == 25)
    }

    /// The game keeps its friend counters only for factions that can own things.
    @Test func aFactionThatOwnsNothingCountsNoFriends() throws {
        let store = WorldStateStore()
        store.set(ActorRelationshipState().setting(4, toward: Self.friend), for: .player, in: nil)
        let runtime = try CrimeFixture.runtime(store: store)
        func allowance(in faction: UInt32) -> Int32? {
            runtime.favourAllowance(in: CrimeFixture.key(faction)) { _ in
                CrimeFixture.state([(faction, 0)])
            }
        }
        #expect(allowance(in: CrimeFixture.Factions.shopkeepers) == 500)
        #expect(allowance(in: CrimeFixture.Factions.tolerant) == nil)
    }

    @Test func onlyAFriendWhoBelongsToTheFactionGrantsAnAllowance() {
        let ally = ActorRelationshipState().setting(3, toward: Self.friend)
        #expect(Self.gold(ally) == 100)
        #expect(Self.gold(ally, member: false) == nil)
        #expect(Self.gold(ally.setting(-1, toward: Self.friend)) == nil)
        #expect(Self.gold(ActorRelationshipState().setting(4, toward: Self.stranger)) == nil)
    }

    @Test func aCheapFactionItemIsNoTheftAndADearOneStillIs() throws {
        let owner = ReferenceOwner.faction(Self.family, requiredRank: 0)
        let world = World()
        world.owner = owner
        world.allowance = 25
        let reporter = try CrimeReporter(runtime: CrimeFixture.runtime(), world: world)
        let chest = CrimeFixture.key(0x700)

        #expect(reporter.verdict(on: chest, item: Self.cheap) == .permitted(owner))
        #expect(reporter.verdict(on: chest, item: Self.dear).isTheft)
        #expect(reporter.verdict(on: chest).isTheft)
        #expect(reporter.verdict(on: chest, item: Self.cheap, by: Self.stranger).isTheft)
    }

    @Test func aWorldThatCannotTellLeavesTheWitnessesFactionToThePlace() {
        #expect(World().crimeFaction(ofWitnesses: [CrimeFixture.key(0x700)]) == .none)
    }

    @Test func anItemTheFriendOwnsThemselvesIsStillTheft() throws {
        let world = World()
        world.owner = .actor(Self.friend)
        world.allowance = 500
        let reporter = try CrimeReporter(runtime: CrimeFixture.runtime(), world: world)
        #expect(reporter.verdict(on: CrimeFixture.key(0x700), item: Self.cheap).isTheft)
    }

    @Test func stolenOriginsMergeByOwnerAndItem() {
        let state = StolenOriginsState()
            .adding(Self.cheap, count: 2, from: Self.family)
            .adding(Self.cheap, count: 1, from: Self.family)
            .adding(Self.dear, count: 0, from: Self.family)
        #expect(state.origins == [StolenOrigin(owner: Self.family, item: Self.cheap, count: 3)])
        #expect(state.removing(Self.cheap, from: Self.family).isEmpty)
    }

    @Test func becomingFriendsClearsTheStolenFlagOnTheirFactionsGoods() throws {
        let store = WorldStateStore()
        let world = FakeCrimeSessionWorld()
        let inventory = try FakeCrimeInventory()
        world.inventory = inventory
        world.memberships[Self.friend] = CrimeFixture.state([(
            CrimeFixture.Factions.shopkeepers,
            0
        )])
        let coordinator = try CrimeCoordinator(
            world: world,
            data: CrimeSessionData(
                runtime: CrimeFixture.runtime(store: store), locations: nil,
                pluginName: CrimeFixture.pluginName
            ),
            witnesses: nil, storyEvents: nil
        )
        let reporter = try #require(coordinator.reporter)
        reporter.reportTheft(
            of: Self.cheap, count: 2, from: CrimeFixture.key(0x700),
            owner: .faction(Self.family, requiredRank: 0)
        )
        coordinator.advanceFavour()
        #expect(inventory.cleared.isEmpty)
        #expect(reporter.runtime.stolenOrigins().origins.count == 1)

        store.set(ActorRelationshipState().setting(1, toward: Self.friend), for: .player, in: nil)
        coordinator.advanceFavour()

        #expect(inventory.cleared == [InventoryStack(item: Self.cheap, count: 2, stolen: true)])
        #expect(reporter.runtime.stolenOrigins().isEmpty)
    }
}
