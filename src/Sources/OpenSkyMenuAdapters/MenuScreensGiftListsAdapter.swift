import Foundation
import OpenSkyCells
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
public import OpenSkyMenus
public import OpenSkyMenusInterface
import OpenSkyProgressionInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface

/// What `MenuScreensGiftListsAdapter` reads from the session.
@MainActor
public protocol MenuScreensGiftListsHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var inventory: any InventoryPort { get }
    var inventoryWorld: any InventoryWorldPort { get }
    var magic: any MagicPort { get }
    var streamer: any CellStreamerPort { get }
    var menuRecords: (any MenuRecordsPort)? { get }
    var mapWorld: any MapWorldPort { get }
    var progression: any ProgressionPort { get }
    var scripts: any ScriptPort { get }
}

/// Part of `MenuScreensWorldAdapter`, over its own narrow host.
public struct MenuScreensGiftListsAdapter {
    public let game: any MenuScreensGiftListsHost
}

extension MenuScreensGiftListsAdapter {
    /// "All" first, then one tab per spell kind in the order the kinds first appear.
    /// All, then one tab per school, shouts, and powers in the menu's order, then the
    /// effects on the player. A tab with no rows is left out.
    var magicMenuCategories: [ItemListCategory] {
        let menu = game.magic.magicMenu
        let skills = game.progression.skillsMenuSkills
        let spells = menu.magicMenuSpells.enumerated().map { index, spell in
            (category: spell.category, row: Self.row(of: spell, tag: index, skills: skills))
        }
        let shouts = menu.magicMenuShouts.enumerated().map { index, shout in
            (category: shout.category, row: Self.row(
                of: shout, tag: Self.shoutTagBase + index, skills: skills
            ))
        }
        let order = menu.magicMenuCategoryOrder
        let tabs = order.compactMap { title -> ItemListCategory? in
            let rows = (spells + shouts).filter { $0.category == title }.map(\.row)
            return rows.isEmpty ? nil : ItemListCategory(label: title, rows: rows)
        }
        let effects = menu.magicMenuActiveEffects.enumerated().map { index, effect in
            ItemListRow(
                tag: UInt32(spells.count + index), name: effect.name, spellCard: effect.card,
                isNegative: effect.isNegative
            )
        }
        let effectsTab = effects.isEmpty
            ? []
            : [ItemListCategory(label: menu.magicMenuActiveEffectsTitle, rows: effects)]
        let all = ItemListCategory(label: "All", rows: (spells + shouts).map(\.row))
        return [all] + tabs + effectsTab
    }

    private static func row(
        of spell: MagicMenuSpell, tag: Int, skills: [SkillsMenuSkill]
    ) -> ItemListRow {
        var card = spell.card
        let school = spell.card?.magicSkill
        card?.school = skills.first { $0.index == school }.map {
            MagicMenuSpellCard.School(
                name: $0.name, level: Int($0.level), percent: $0.progress * 100
            )
        }
        var row = ItemListRow(
            tag: UInt32(tag), name: spell.name, isEquipped: spell.isReadied,
            hands: spell.hands, spellCard: card
        )
        row.displayObject = spell.displayObject
        return row
    }

    public func modelPath(ofDisplayObject object: ResolvedFormID) -> String? {
        game.menuRecords?.presentationRecords?.model(ofStatic: object)
    }

    /// Shout rows carry tags from here on, past any spell or effect row.
    static let shoutTagBase = 1 << 20

    public func readySpell(at index: Int, _ press: HandPress) -> String {
        if index >= Self.shoutTagBase {
            return game.magic.magicMenu.readyShout(
                at: index - Self.shoutTagBase, texts: game.mapWorld.settingTexts()
            )
        }
        return game.magic.menuLines.useKnownSpellLine(at: index, press)
    }

    public func shoutUnlockStep(at index: Int) -> ShoutUnlockStep? {
        guard index >= Self.shoutTagBase else { return nil }
        return game.magic.magicMenu.shoutUnlockStep(
            at: index - Self.shoutTagBase, texts: game.mapWorld.settingTexts()
        )
    }

    public func unlockShout(at index: Int) -> ShoutUnlockReply {
        game.magic.magicMenu.unlockShout(at: index - Self.shoutTagBase)
    }
}

extension MenuScreensGiftListsAdapter {
    var nearestActor: ReferenceKey? {
        game.actorWorld.nearestActorValueHolder()?.key
    }

    public func giftCategories(
        actor: ReferenceKey,
        request: GiftMenuRequest
    ) -> [ItemListCategory] {
        guard
            let runtime = game.inventory.runtime?.inventory,
            let giver = request.giving ? .player : game.streamer.residents
                .inventoryHolder(of: actor)
        else { return [] }
        let cards = game.inventory.itemCards
        let items = InventoryMenuModel.build(
            holder: giver, runtime: runtime, naming: { cards.shownName(of: $0, copy: $1) }
        )
        let rows = items.giftRows(for: request) { giftIdentities(of: $0) }
        return [ItemListCategory(label: "All", rows: rows)]
    }

    /// The item and its keywords as form list entries, for a gift filter.
    private func giftIdentities(of item: FormID) -> Set<ReferenceKey> {
        guard
            let data = game.menuRecords, let lists = data.formListStore,
            let plugin = data.magicItemPluginName
        else { return [] }
        let keywords = game.inventoryWorld.itemKeywords(of: item) ?? []
        return Set(([item] + keywords).compactMap {
            lists.resolvedID($0, fromPlugin: plugin).map(ReferenceKey.init(resolved:))
        })
    }

    /// A gift past the receiver's `CarryWeight`, as the game greys its row.
    public func giftRefusal(_ item: FormID, actor: ReferenceKey, giving: Bool) -> String? {
        guard
            giving,
            let other = game.streamer.residents.inventoryHolder(of: actor),
            game.inventory.teammateTrades.teammateRefusal(
                .store, item: item, teammate: other
            ) == .overencumbered
        else { return nil }
        return game.mapWorld.settingTexts(TeammateTradeText.self)[.itemTooHeavy]
    }

    public func give(_ row: ItemListRow, actor: ReferenceKey, giving: Bool) -> GiftMove {
        guard
            let runtime = game.inventory.runtime?.inventory,
            let other = game.streamer.residents.inventoryHolder(of: actor)
        else { return GiftMove(text: "No inventory", moved: false) }
        let item = FormID(row.tag)
        let name = game.inventory.name(of: item)
        let giver = giving ? InventoryHolder.player : other
        if giving, game.inventory.scriptItems.keepsQuestItem(item, from: actor) {
            let notice = game.inventory.containerTrade.tradeTexts.questItem
            return GiftMove(text: notice, moved: false)
        }
        let worn = runtime.inventory(of: other).equipped
        do {
            try runtime.movingRow(row.copy, of: item, in: giver) {
                try runtime.transfer(item, count: 1, from: giver, to: giving ? other : .player)
            }
            game.inventory.teammateTrades.giftMoved(
                item, with: other, giving: giving, wornBefore: worn
            )
            return GiftMove(text: giving ? "Gave \(name)" : "Received \(name)", moved: true)
        } catch {
            return GiftMove(text: "Not moved: \(error)", moved: false)
        }
    }

    public func answerGiftMenu(token: UInt64, total: Int32) {
        game.scripts.runtime?.scheduler.answer(token, returning: .integer(total))
    }
}
