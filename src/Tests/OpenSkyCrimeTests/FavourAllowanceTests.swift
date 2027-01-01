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
    /// A container's record has no gold value.
    private static let container = FormID(0xA03)
    private static let dear = FormID(0xA02)

    /// Answers one faction-owned reference and two item values.
    private final class World: CrimeWorld {
        func storyActor(of _: ReferenceOwner) -> ReferenceKey? {
            nil
        }

        func storyActor(sharingBaseOf _: ReferenceKey) -> ReferenceKey? {
            nil
        }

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
            [FavourAllowanceTests.cheap: 25, FavourAllowanceTests.container: 0][item] ?? 26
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

    @Test func aWorldWithNoCrimeFactionsLetsNobodyChargeABeastChange() {
        #expect(World().beastChangeFaction(witness: Self.friend) == nil)
    }

    @Test func aWorldThatCannotTellNamesNoFriendTrespasserOrUniqueOwner() {
        let owner = ReferenceOwner.actor(Self.friend)
        #expect(!World().isPlayerFriend(of: owner))
        #expect(!World().isTrespassing(.player))
        #expect(!World().isUniqueOwner(Self.friend, owner))
    }

    @Test func anInventoryWithoutOwnersHoldsNothingStolen() throws {
        let inventory = try FakeCrimeInventory()
        let holder = InventoryHolder(key: .player, owner: .player, cell: nil)
        try inventory.add(Self.cheap, count: 2, to: holder)
        #expect(inventory.judgedInventory(of: holder) == inventory.inventory(of: holder))
        #expect(!inventory.isStolen(Self.cheap, copy: ItemCopy()))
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
        #expect(reporter.verdict(on: chest, item: Self.container) == .permitted(owner))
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

    @Test func aWorldWithoutOwnersNamesNoVictimOfATheft() {
        let event = CrimeEvent(kind: .theft, perpetrator: .player)
        let owner = ReferenceOwner.actor(Self.friend)
        #expect(World().theftVictim(of: event, owner: owner, ownersCount: true) == nil)
        #expect(World().crimeParty(Self.friend, for: .theft) == CrimeParty(key: Self.friend))
        #expect(!World().isAmmunition(Self.cheap))
        #expect(!World().isHostile(Self.friend, toward: .player))
    }
}
