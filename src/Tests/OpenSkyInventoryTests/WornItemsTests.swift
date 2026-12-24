// The one read of everything an actor wears, against the reads per item.

import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct WornItemsTests {
    private typealias Fixture = InventoryBaselineFixture

    private let player = InventoryHolder.player

    @Test func theWornItemsCarryTheQualityOfTheirBestCopy() throws {
        let runtime = try EquipmentRuntime(
            inventory: InventoryRuntime(store: WorldStateStore(), baselines: Fixture.resolver()),
            catalog: EquipmentCatalog.build(from: ESMFile(data: Fixture.pluginBytes()))
        )
        #expect(runtime.inventory.wornItems(of: player).isEmpty)
        for item in [Fixture.sword, Fixture.cuirass] {
            try runtime.inventory.add(item, count: 2, to: player)
        }
        runtime.inventory.editCopy(
            of: Fixture.sword, in: player, where: { _ in true }, { $0.level = 3 }
        )
        try runtime.equip(Fixture.sword, on: player)
        try runtime.equip(Fixture.cuirass, on: player)

        let worn = runtime.inventory.wornItems(of: player)
        #expect(worn.map(\.item) == runtime.equipped(on: player))
        #expect(worn.map(\.temperLevel)
            == worn.map { runtime.inventory.temperLevel(of: $0.item, in: player) })
        #expect(worn.first { $0.item == Fixture.sword }?.temperLevel == 3)
        #expect(worn.first { $0.item == Fixture.cuirass }?.temperLevel == 0)
    }
}
