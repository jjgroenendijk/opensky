// The vendor shell over a fake world: it reads the memberships, the stock,
// the hour, and item keywords, and hands them to the core. The decisions are
// tested in `VendorCoreTests`.

import Foundation
@testable import OpenSkyFactionsInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
import Testing

@MainActor
struct VendorCoordinatorTests {
    private typealias IDs = VendorRulesTests.IDs

    private final class FakeWorld: VendorWorld {
        var memberships: [ReferenceKey: ActorFactionState] = [:]
        var owners: [ReferenceKey: InventoryOwner] = [:]
        var keywords: [FormID: [FormID]] = [:]
        var hourOfDay: Float?
        var unpausedSeconds: Double = 0

        func factionMemberships(of actor: ReferenceKey) -> ActorFactionState? {
            memberships[actor]
        }

        func placedOwner(of key: ReferenceKey) -> InventoryOwner? {
            owners[key]
        }

        func cellLocation(of _: ReferenceKey) -> CellSceneLocation? {
            .interior(FormID(0x500))
        }

        func itemKeywords(of item: FormID) -> [FormID]? {
            keywords[item]
        }

        /// Nil for an actor that is not loaded.
        var placeFacts: VendorPlaceFacts? = VendorPlaceFacts(
            position: .zero, cell: nil, target: nil
        )
        var failingCondition: String?
        var totalGameHours: Double?
        var vendorRestockLedger = VendorRestockLedger()
        var restocked: [ReferenceKey] = []

        func vendorPlaceFacts(of _: ReferenceKey, for _: VendorPlace) -> VendorPlaceFacts? {
            placeFacts
        }

        func failingVendorCondition(
            _: ConditionList, sourcePlugin _: String, merchant _: ReferenceKey
        ) -> String? {
            failingCondition
        }

        func restockMerchantChest(_ chest: ReferenceKey) {
            restocked.append(chest)
        }

        var playerVendorBypass = VendorBypass()
    }

    private static let merchant = ReferenceKey.plugin(name: "vendors.esm", objectID: 0x900)
    private static let chest = VendorRulesTests.key(IDs.chest)

    private static func coordinator(_ world: FakeWorld) throws -> VendorCoordinator {
        try VendorCoordinator(
            core: VendorCore(
                resolver: VendorRulesTests.resolver(),
                itemPluginName: VendorRulesTests.pluginName
            ),
            world: world
        )
    }

    @Test func aResidentMerchantChestIsTheCounterparty() throws {
        let world = FakeWorld()
        world.memberships[Self.merchant] = VendorRulesTests.memberships([IDs.pawnbroker])
        world.owners[Self.chest] = .container(base: FormID(0x701))
        let found = try Self.coordinator(world).counterparty(for: Self.merchant).get()
        #expect(found.vendor.faction == VendorRulesTests.key(IDs.pawnbroker))
        #expect(found.holder == InventoryHolder(
            key: Self.chest,
            owner: .container(base: FormID(0x701)),
            cell: .interior(FormID(0x500))
        ))
    }

    @Test func theOverrideFactionReplacesTheMemberships() throws {
        let world = FakeWorld()
        world.owners[Self.chest] = .container(base: FormID(0x701))
        let found = try Self.coordinator(world).counterparty(
            for: Self.merchant,
            vendorFaction: VendorRulesTests.key(IDs.fence)
        ).get()
        #expect(found.vendor.buysStolen)
    }

    @Test func rulesReadTheItemKeywordsFromTheWorld() throws {
        let world = FakeWorld()
        let item = FormID(0x40)
        world.keywords[item] = [FormID(IDs.key)]
        let coordinator = try Self.coordinator(world)
        let pawnbroker = try #require(
            coordinator.core.vendor(faction: VendorRulesTests.key(IDs.pawnbroker))
        )
        #expect(coordinator.rules(for: pawnbroker).refusal(for: item)
            == .vendorDoesNotTrade(item: item))
        #expect(coordinator.rules(for: pawnbroker).refusal(for: FormID(0x41)) == nil)
        #expect(coordinator.rules(for: nil).refusal(for: item) == nil)
    }

    @Test func aClosedVendorRefusesToOpenTheBarter() throws {
        let world = FakeWorld()
        world.memberships[Self.merchant] = VendorRulesTests.memberships([IDs.pawnbroker])
        world.owners[Self.chest] = .container(base: FormID(0x701))
        world.hourOfDay = 3
        let coordinator = try Self.coordinator(world)
        let name = try #require(coordinator.vendor(of: Self.merchant)).factionName
        #expect(coordinator.counterparty(for: Self.merchant) == .failure(.notTrading(
            factionName: name, .closed(VendorHours(start: 8, end: 20))
        )))
    }

    @Test func servicesNeedATradingFactionWithAList() throws {
        let world = FakeWorld()
        world.memberships[Self.merchant] = VendorRulesTests.memberships([IDs.pawnbroker])
        world.hourOfDay = 12
        let coordinator = try Self.coordinator(world)
        #expect(coordinator.offersServices(Self.merchant))
        #expect(!coordinator.offersServices(VendorRulesTests.key(0x901)))

        world.memberships[Self.merchant] = VendorRulesTests.memberships([IDs.listless])
        #expect(try !Self.coordinator(world).offersServices(Self.merchant))
        world.memberships[Self.merchant] = VendorRulesTests.memberships([IDs.pawnbroker])
        world.hourOfDay = 21
        #expect(try !Self.coordinator(world).offersServices(Self.merchant))
    }

    /// The condition function keeps a chosen faction past closing time, until another
    /// check chooses again 20 seconds after the last choice.
    @Test func theChosenFactionIsKeptForTwentySeconds() throws {
        let world = FakeWorld()
        world.memberships[Self.merchant] = VendorRulesTests.memberships([IDs.pawnbroker])
        world.owners[Self.chest] = .container(base: FormID(0x701))
        world.hourOfDay = 19
        let coordinator = try Self.coordinator(world)
        _ = try coordinator.counterparty(for: Self.merchant).get()

        world.hourOfDay = 21
        world.unpausedSeconds = 19
        _ = try coordinator.counterparty(for: Self.merchant).get()
        world.unpausedSeconds = 60
        #expect(coordinator.offersServices(Self.merchant))
        #expect(throws: BarterOpenRefusal.self) {
            try coordinator.counterparty(for: Self.merchant).get()
        }
        #expect(!coordinator.offersServices(Self.merchant))
    }

    @Test func aRefusedChoiceIsTriedAgainAfterTwentySeconds() throws {
        let world = FakeWorld()
        world.memberships[Self.merchant] = VendorRulesTests.memberships([IDs.pawnbroker])
        world.hourOfDay = 7
        world.unpausedSeconds = 100
        let coordinator = try Self.coordinator(world)
        #expect(!coordinator.offersServices(Self.merchant))
        world.hourOfDay = 9
        world.unpausedSeconds = 119
        #expect(!coordinator.offersServices(Self.merchant))
        world.unpausedSeconds = 120
        #expect(coordinator.offersServices(Self.merchant))
        world.hourOfDay = 21
        world.unpausedSeconds = 5
        #expect(coordinator.vendor(of: Self.merchant) != nil)
        #expect(!coordinator.offersServices(Self.merchant), "a load turned the clock back")
    }

    @Test func anActorThatIsNotLoadedDoesNotTrade() throws {
        let world = FakeWorld()
        world.memberships[Self.merchant] = VendorRulesTests.memberships([IDs.pawnbroker])
        world.owners[Self.chest] = .container(base: FormID(0x701))
        world.placeFacts = nil
        #expect(try Self.coordinator(world).counterparty(for: Self.merchant)
            == .failure(.actorNotLoaded))
    }

    @Test func aChestRestocksOnlyAfterTheInterval() throws {
        let world = FakeWorld()
        world.memberships[Self.merchant] = VendorRulesTests.memberships([IDs.pawnbroker])
        world.owners[Self.chest] = .container(base: FormID(0x701))
        world.totalGameHours = 100
        let coordinator = try Self.coordinator(world)
        _ = coordinator.counterparty(for: Self.merchant)
        #expect(world.vendorRestockLedger.stockedAt[Self.chest] == 100)
        world.totalGameHours = 147
        _ = coordinator.counterparty(for: Self.merchant)
        #expect(world.restocked.isEmpty)
        world.totalGameHours = 148
        _ = coordinator.counterparty(for: Self.merchant)
        #expect(world.restocked == [Self.chest])
        #expect(world.vendorRestockLedger.stockedAt[Self.chest] == 148)
        #expect(coordinator.makeAllRestocksDue() == 1)
        _ = coordinator.counterparty(for: Self.merchant)
        #expect(world.restocked.count == 2)
    }
}
