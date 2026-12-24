// The gift menu lists the honest copies, moves the chosen ones, and answers the script that
// waits on it.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyGameData
import OpenSkyMagicInterface
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

@MainActor
struct GiftMenuCoordinatorTests {
    private static let trainer = ReferenceKey(
        resolved: ResolvedFormID(plugin: "Skyrim.esm", objectID: 0x13BB9)
    )

    @Test func giftGivesTheSelectedItem() {
        let world = FakeMenuScreenWorld()
        world.nearestTrainer = Self.trainer
        world.categories = [ItemListCategory(label: "All", rows: [
            ItemListRow(tag: 0x12EB7, name: "Iron Dagger", count: 2)
        ])]
        let menu = GiftMenuCoordinator(menuMode: MenuModeController(), world: world)
        #expect(menu.openNearest())
        menu.route(.button(.accept))
        #expect(world.actions == ["give 77495 true"])
        world.giftRefusalText = "The item is too heavy to carry."
        menu.route(.button(.accept))
        #expect(world.actions == ["give 77495 true"])
        #expect(world.hudLines == ["The item is too heavy to carry."])
        #expect(menu.auxiliary() == nil)
        #expect(menu.slider(1, accepted: nil) == "No slider")
        menu.requestClose()
        #expect(!menu.isOpen)
    }

    /// docs/skyrim/ui/inventory-menu.md#gift-menu: two gems and a dagger return 210.
    @Test func aScriptGetsTheValueOfEveryMovedItem() throws {
        let world = FakeMenuScreenWorld()
        var gem = ItemListRow(tag: 1, name: "Gem", count: 2)
        gem.value = 100
        var dagger = ItemListRow(tag: 2, name: "Dagger")
        dagger.value = 10
        world.categories = [ItemListCategory(label: "All", rows: [gem, dagger])]
        let menu = GiftMenuCoordinator(menuMode: MenuModeController(), world: world)
        let request = GiftMenuRequest(giving: true)
        let token = try #require(menu.openForScript(actor: Self.trainer, request: request))
        #expect(menu.openForScript(actor: Self.trainer, request: request) == nil)
        menu.route(.button(.accept))
        menu.route(.button(.accept))
        menu.route(.move(.down))
        menu.route(.button(.accept))
        world.giftMoves = false
        menu.route(.button(.accept))
        #expect(world.giftAnswers.isEmpty)
        menu.requestClose()
        #expect(world.giftAnswers == [token: 210])
        let next = try #require(menu.openForScript(actor: Self.trainer, request: request))
        menu.requestClose()
        #expect(world.giftAnswers == [token: 210, next: 0])
        #expect(next != token)
    }

    /// The movie picks its title from the first value; the second is false on every open.
    @Test func theMovieLearnsWhoGives() throws {
        let world = FakeMenuScreenWorld()
        let menu = GiftMenuCoordinator(menuMode: MenuModeController(), world: world)
        _ = menu.openForScript(actor: Self.trainer, request: GiftMenuRequest(giving: true))
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let log = MenuMovieCallLog(runtime: runtime, names: ["SetMenuInfo"])
        menu.activateMovie(runtime)
        #expect(log.arguments(of: "SetMenuInfo") == [.boolean(true), .boolean(false)])
    }

    @Test func aGiftFilterKeepsMatchingHonestItems() {
        let food = ReferenceKey(resolved: ResolvedFormID(plugin: "Skyrim.esm", objectID: 0x8CDEA))
        let bread = ReferenceKey(resolved: ResolvedFormID(plugin: "Skyrim.esm", objectID: 0x65C9F))
        let request = GiftMenuRequest(giving: true, filter: [food])
        #expect(request.shows(stolen: false, identities: [bread, food]))
        #expect(!request.shows(stolen: true, identities: [bread, food]))
        #expect(!request.shows(stolen: false, identities: [bread]))
        #expect(GiftMenuRequest(giving: true).shows(stolen: false, identities: []))
    }

    @Test func aGiftListShowsEachCopysNameAndLeavesOutStolenCopies() {
        func entry(_ item: UInt32, _ name: String, count: Int32, stolen: Int32 = 0)
            -> InventoryMenuEntry
        {
            InventoryMenuEntry(
                item: FormID(item), name: name, count: count, weight: 1, value: 1,
                isEquipped: false, family: .weapon, stolenCount: stolen
            )
        }
        let items = InventoryMenuModel(
            allEntries: [
                entry(0x10, "Iron Sword", count: 3, stolen: 1),
                entry(0x10, "Iron Sword (Fine)", count: 1),
                entry(0x11, "Silver Ring", count: 1, stolen: 1)
            ],
            categories: [], carriedWeight: 0, gold: 0
        )
        let honest = items.giftRows(for: GiftMenuRequest(giving: true)) { _ in [] }
        #expect(honest.map(\.name) == ["Iron Sword", "Iron Sword (Fine)"])
        #expect(honest.map(\.count) == [2, 1])
        #expect(honest.map(\.tag) == [0x10, 0x10])
        let all = items.giftRows(
            for: GiftMenuRequest(giving: true, showsStolenItems: true)
        ) { _ in [] }
        #expect(all.map(\.count) == [3, 1, 1])
    }
}
