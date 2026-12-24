// A scroll's card says what its main effect changes: 0 is Health, 1 is Magicka, and 2 is
// everything else.

import OpenSkyEngineTesting
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyWorldState
import Testing

@MainActor
struct ScrollCardTests {
    @Test func theCardNamesWhatTheMainEffectChanges() throws {
        let inventory = try InventoryRuntime(
            store: WorldStateStore(), baselines: AlchemyFixture.resolver()
        )
        let references = FakeWorldReferences(entries: [], cell: WorldItemRuntimeTests.cell)
        var data = InventorySessionData(
            items: WorldItemRuntime(inventory: inventory, references: references)
        )
        data.alchemy.effects = try AlchemyFixture.effects()
        data.alchemy.pluginName = AlchemyFixture.pluginName
        let coordinator = InventoryCoordinator(
            world: InventoryCoordinatorTests.FakeWorld(), lockWorld: FakeLockWorld(), data: data
        )
        let cards = coordinator.itemCards
        #expect(cards.itemCard(for: AlchemyFixture.scroll)?.potionType == 0)
        #expect(cards.itemCard(for: AlchemyFixture.poison)?.potionType == nil)
    }

    @Test(arguments: [("Heal Rate Mult", 0), ("Magicka Rate", 1), ("Stamina", 2)])
    func theActorValueSetsTheType(name: String, type: Int) throws {
        let index = try #require(ActorValueIdentity.index(named: name))
        #expect(ScrollCard.potionType(actorValue: index) == type)
        #expect(ScrollCard.potionType(actorValue: nil) == 2)
    }
}
