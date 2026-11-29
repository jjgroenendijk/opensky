// The embedded weapons an NPC base loses when its 3D lacks their node. Synthetic entries.

import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyWorldState
import Testing

@MainActor
struct EmbeddedWeaponPruneTests {
    private func entry(_ item: UInt32) -> ContainerEntry {
        ContainerEntry(
            item: FormID(item),
            count: 1,
            owner: nil,
            ownerCondition: nil,
            condition: nil
        )
    }

    /// 0x10 and 0x11 are embedded on `BoltNode`, 0x12 on `Missing`, 0x20 is a plain item.
    private func node(_ item: FormID) -> String? {
        switch item.rawValue {
        case 0x10, 0x11: "BoltNode"
        case 0x12: "Missing"
        default: nil
        }
    }

    @Test func aWeaponWhoseNodeTheModelHasStays() {
        let removed = EmbeddedWeaponPrune.removed(
            from: [entry(0x10), entry(0x20)], embeddedNode: node, hasNode: { $0 == "BoltNode" }
        )
        #expect(removed.isEmpty)
    }

    @Test func aWeaponWhoseNodeIsMissingGoes() {
        let removed = EmbeddedWeaponPrune.removed(
            from: [entry(0x20), entry(0x12)], embeddedNode: node, hasNode: { $0 == "BoltNode" }
        )
        #expect(removed.map(\.item) == [FormID(0x12)])
    }

    /// The entry after a removed one takes its slot and is not checked.
    @Test func theEntryAfterARemovalIsNotChecked() {
        let removed = EmbeddedWeaponPrune.removed(
            from: [entry(0x12), entry(0x10), entry(0x12)], embeddedNode: node,
            hasNode: { _ in false }
        )
        #expect(removed.map(\.item) == [FormID(0x12), FormID(0x12)])
    }

    @Test func aBaseIsCheckedOnce() {
        let prunes = EmbeddedWeaponPrunes()
        #expect(prunes.record([entry(0x12)], for: FormID(0x500)))
        #expect(!prunes.record([], for: FormID(0x500)))
        #expect(prunes.removed[FormID(0x500)]?.map(\.item) == [FormID(0x12)])
    }
}

/// The runtime side: a pruned weapon leaves the baseline of every reference of the base.
@MainActor
struct EmbeddedWeaponRuntimeTests {
    private typealias Fixture = InventoryBaselineFixture

    private func holder(_ objectID: UInt32) -> InventoryHolder {
        InventoryHolder(
            key: .plugin(name: "skyrim.esm", objectID: objectID),
            owner: .actor(base: Fixture.armedActor), cell: nil
        )
    }

    @Test func aWeaponWithoutAnEmbeddedNodeStays() throws {
        let inventory = try InventoryRuntime(
            store: WorldStateStore(),
            baselines: Fixture.resolver()
        )
        inventory.pruneEmbeddedWeapons(of: Fixture.armedActor) { _ in false }
        #expect(inventory.embeddedWeaponPrunes.checked.contains(Fixture.armedActor))
        #expect(inventory.count(of: Fixture.sword, in: holder(0xA01)) == 1)
    }

    @Test func aPrunedWeaponLeavesEveryReferenceOfTheBase() throws {
        let inventory = try InventoryRuntime(
            store: WorldStateStore(),
            baselines: Fixture.resolver()
        )
        let sword = ContainerEntry(
            item: Fixture.sword, count: 1, owner: nil, ownerCondition: nil, condition: nil
        )
        inventory.embeddedWeaponPrunes.record([sword], for: Fixture.armedActor)
        for objectID: UInt32 in [0xA01, 0xA02] {
            #expect(inventory.count(of: Fixture.sword, in: holder(objectID)) == 0)
            #expect(inventory.count(of: Fixture.greatsword, in: holder(objectID)) == 1)
        }
    }
}
