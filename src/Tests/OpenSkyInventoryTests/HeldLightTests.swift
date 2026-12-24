// The carried light an actor has in its hand.

import Foundation
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
import OpenSkyWorldState
import Testing

@MainActor
struct HeldLightTests {
    private static let torch = FormID(0x30)

    @Test func onlyAnEquippedLightIsHeld() throws {
        var data = Data(count: 12)
        data.appendUInt32(0x2)
        data.append(Data(count: 32))
        let file = try ESMFile(data: ESMFixture.tes4() + ESMFixture.topGroup(
            "LIGH", contents: ESMFixture.record(
                "LIGH", formID: Self.torch.rawValue, data: ESMFixture.field("DATA", data)
            )
        ))
        let inventory = InventoryRuntime(
            store: WorldStateStore(), baselines: InventoryBaselineResolver.build(from: file)
        )
        var session = InventorySessionData(items: WorldItemRuntime(
            inventory: inventory,
            references: FakeWorldReferences(entries: [], cell: WorldItemRuntimeTests.cell)
        ))
        session.equipment = EquipmentCatalog.build(from: file)
        let conditions = InventoryCoordinator(
            world: InventoryCoordinatorTests.FakeWorld(), lockWorld: FakeLockWorld(), data: session
        ).itemConditions
        try inventory.add(Self.torch, count: 1, to: .player)
        #expect(conditions.heldLight(of: .player) == nil)
        inventory.equip(Self.torch, on: .player)
        #expect(conditions.heldLight(of: .player) == Self.torch)
        #expect(conditions.heldLight(of: .generated(0x77)) == nil)
    }
}
