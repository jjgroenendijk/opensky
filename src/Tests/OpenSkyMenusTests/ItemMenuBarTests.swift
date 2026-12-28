// The object the bar under an item menu gets, and the arguments of each menu.

import OpenSkyFormatsSWF
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
@testable import OpenSkyMenus
import Testing

@MainActor
struct ItemMenuBarTests {
    private static var bar: ItemMenuBar {
        var bar = ItemMenuBar(gold: 12, carried: 30.5)
        bar.armour = 41.25
        bar.capacity = 300.4
        bar.meters = [
            .health: .init(current: 80, full: 120, base: 100),
            .magicka: .init(current: 90, full: 90, base: 100),
            .stamina: .init(current: 100, full: 100, base: 100)
        ]
        bar.voicePoints = 3
        bar.fullVoicePoints = 5
        bar.dragonSouls = "2 Dragon Souls"
        return bar
    }

    @Test func theFieldsFollowTheGamesRounding() {
        let fields = Self.bar.fields
        #expect(fields["encumbrance"] == .integer(31))
        #expect(fields["maxEncumbrance"] == .integer(300))
        #expect(fields["armor"] == .number(41.25))
        #expect(fields["gold"] == .integer(12))
        #expect(fields["health"] == .number(80))
        #expect(fields["maxHealth"] == .number(120))
        #expect(fields["healthColor"] == .string("#189515"))
        #expect(fields["magickaColor"] == .string("#FF0000"))
        #expect(fields["staminaColor"] == .string("#FFFFFF"))
        #expect(fields["maxShoutPoints"] == .number(5))
        #expect(fields["dragonSoulText"] == .string("2 Dragon Souls"))
        #expect(fields["warmth"] == nil, "a missing field hides the line")
        var warm = Self.bar
        warm.warmth = 20
        #expect(warm.fields["warmth"] == .number(20))
    }

    private static func model(_ mode: ContainerMenuModel.Mode) -> ContainerMenuModel {
        ContainerMenuModel(
            mode: mode,
            container: InventoryMenuModel(
                allEntries: [], categories: [], carriedWeight: 0, gold: 750
            ),
            player: .empty, pricing: ContainerMenuModel.empty.pricing, containerName: "Lucan"
        )
    }

    @Test func theBarterMenuAlsoGetsBothPurses() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let log = MenuMovieCallLog(runtime: runtime, names: ["UpdatePlayerInfo"])
        Self.bar.publish(for: Self.model(.barter), runtime: runtime)
        let barter = try #require(log.arguments(of: "UpdatePlayerInfo"))
        #expect(barter.count == 4)
        #expect(barter.prefix(3) == [.integer(12), .integer(750), .string("Lucan")])

        Self.bar.publish(for: Self.model(.container), runtime: runtime)
        let container = try #require(log.arguments(of: "UpdatePlayerInfo"))
        #expect(container.count == 1)
        guard case let .object(info)? = container.first else {
            Issue.record("no info object")
            return
        }
        #expect(info.ownProperty("gold")?.value == .integer(12))
    }

    @Test func theItemCardCarriesTheDifferences() {
        var card = InventoryItemCard(layout: .weapon, name: "", kind: "", value: 1, weight: 1)
        #expect(InventoryMenuMovieBridge.itemCardInfo(card)["damageChange"] == nil)
        card.damageChange = -8
        card.armourChange = 3
        let info = InventoryMenuMovieBridge.itemCardInfo(card)
        #expect(info["damageChange"] == .integer(-8))
        #expect(info["armorChange"] == .integer(3))
    }

    /// The movie shows "To steal" as soon as the field is there.
    @Test func onlyAnOpenPocketSendsTheChance() {
        var card = InventoryItemCard(layout: .weapon, name: "", kind: "", value: 1, weight: 1)
        #expect(InventoryMenuMovieBridge.itemCardInfo(card)["pickpocketChance"] == nil)
        card.pickpocketChance = 22
        #expect(InventoryMenuMovieBridge.itemCardInfo(card)["pickpocketChance"] == .integer(22))
    }

    @Test func aSpellCardCarriesItsSchool() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let log = MenuMovieCallLog(runtime: runtime, names: ["UpdateItemCardInfo"])
        var card = MagicMenuSpellCard(
            kind: .spell, effects: "", cost: 1, costIsPerSecond: false, level: "Novice"
        )
        card.school = .init(name: "Destruction", level: 20, percent: 50)
        InventoryMenuMovieBridge.publishSpellCard(card, name: "Flames", runtime: runtime)
        guard case let .object(info)? = log.arguments(of: "UpdateItemCardInfo")?.first else {
            Issue.record("no card")
            return
        }
        #expect(info.ownProperty("magicSchoolName")?.value == .string("Destruction"))
        #expect(info.ownProperty("magicSchoolLevel")?.value == .integer(20))
        #expect(info.ownProperty("magicSchoolPct")?.value == .number(50))
    }
}
