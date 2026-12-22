// The quest text data of a reference goes onto the copy a pick-up brings, and a drop gives
// it to the new reference.

import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
@testable import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyQuestsInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct WorldItemQuestTextTests {
    private typealias World = WorldItemRuntimeTests
    private static let item = InventoryBaselineFixture.lockpick
    private static let second = FormID(0x0000_0701)

    private static func name(quest: UInt32) -> QuestDisplayName {
        QuestDisplayName(message: FormID(0x500), quest: FormID(quest), run: 3)
    }

    private static func key(_ reference: FormID) -> ReferenceKey {
        .plugin(name: "skyrim.esm", objectID: reference.objectID)
    }

    /// Two references with one base, each bound by its own quest.
    private static func harnessWithBothTaken() throws -> World.Harness {
        let harness = try World.harness(entries: [
            World.entry(formID: World.looseItem, base: item),
            World.entry(formID: second, base: item)
        ])
        harness.store.set(name(quest: 0x100), for: key(World.looseItem), in: World.cell)
        harness.store.set(name(quest: 0x200), for: key(second), in: World.cell)
        for reference in [World.looseItem, second] {
            _ = try harness.runtime.take(
                World.interaction(reference: reference, base: item, action: .take)
            )
        }
        return harness
    }

    @Test func eachPickedUpCopyKeepsItsOwnQuest() throws {
        let harness = try Self.harnessWithBothTaken()
        let texts = harness.runtime.inventory.copies(of: Self.item, in: .player).map(\.questText)
        #expect(Set(texts) == [
            ItemQuestText(message: FormID(0x500), quest: FormID(0x100), run: 3),
            ItemQuestText(message: FormID(0x500), quest: FormID(0x200), run: 3)
        ])
    }

    @Test func aDroppedCopyGivesItsQuestToTheReference() throws {
        let harness = try Self.harnessWithBothTaken()
        let inventory = harness.runtime.inventory
        let copy = try #require(inventory.copies(of: Self.item, in: .player).first {
            $0.questText?.quest == FormID(0x100)
        })
        let dropped = try inventory.acting(on: copy, of: Self.item, in: .player) {
            try harness.runtime.drop(
                Self.item, at: DropPlacement(location: World.cell, position: .zero)
            )
        }
        #expect(harness.store.component(QuestDisplayName.self, for: dropped)
            == Self.name(quest: 0x100))
        #expect(inventory.copies(of: Self.item, in: .player).map(\.questText?.quest)
            == [FormID(0x200)])
    }

    @Test func aPlainReferenceBringsACopyThatOnlyNamesIt() throws {
        let harness = try World.harness(entries: [
            World.entry(formID: World.looseItem, base: Self.item)
        ])
        try harness.runtime.take(
            World.interaction(reference: World.looseItem, base: Self.item, action: .take)
        )
        let copies = harness.runtime.inventory.copies(of: Self.item, in: .player)
        #expect(copies.map(\.kind) == [.plain])
        #expect(copies.first?.reference?.key == .plugin(
            name: "skyrim.esm", objectID: World.looseItem.objectID
        ))
    }
}
