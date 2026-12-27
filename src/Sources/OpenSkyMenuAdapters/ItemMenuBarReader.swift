// Reads the player's numbers for the bar under an item menu.
// See docs/skyrim/ui/item-menu-bar.md#the-call.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMenus
import OpenSkyProgressionInterface
public import OpenSkySessionInterface
import OpenSkyWorldState

/// What `ItemMenuBarReader` reads from the session.
@MainActor
public protocol ItemMenuBarHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var combat: any CombatPort { get }
    var inventory: any InventoryPort { get }
    var mapWorld: any MapWorldPort { get }
    var perks: any PerkPort { get }
    var runtimeState: any RuntimeStatePort { get }
}

struct ItemMenuBarReader {
    let game: any ItemMenuBarHost

    /// The actor value the game adds to the warmth of the worn items.
    private static let warmthIndex: Int32 = 76

    var bar: ItemMenuBar {
        var bar = ItemMenuBar()
        readInventory(into: &bar)
        readActorValues(into: &bar)
        return bar
    }

    private func readInventory(into bar: inout ItemMenuBar) {
        guard let inventory = game.inventory.runtime?.inventory else { return }
        let stats = game.combat.shownGearStats
        let model = InventoryMenuModel.build(holder: .player, runtime: inventory)
        let worn = model.allEntries.filter(\.isEquipped)
        if let numbers = GearNumbers(items: inventory.baselines.items, stats: stats) {
            bar.gear = WornGear(rows: worn, numbers: numbers)
        }
        bar.gold = model.gold
        bar.carried = game.inventory.armourWeights.playerCarriedWeight
        let cards = game.inventory.itemCards
        bar.armour = stats.armourBonus + worn.reduce(0) { sum, row in
            let card = InventoryMenuMovieBridge.card(for: row, stats: stats) {
                cards.itemCard(for: $0)
            }
            return sum + (card?.armourRating ?? 0)
        }
        let survival = game.runtimeState.globalResolution()
            .floatValue(editorID: SurvivalModeCore.toggleEditorID)
        if survival == 1 {
            let warmth = worn.reduce(0) { $0 + (cards.itemCard(for: $1.item)?.warmth ?? 0) }
            bar.warmth = Float(warmth) + (value(at: Self.warmthIndex) ?? 0)
        }
    }

    private func readActorValues(into bar: inout ItemMenuBar) {
        guard let values = game.actorValues.runtime else { return }
        let (current, full) = (values.current(of: .player), values.maximums(of: .player))
        for kind in ActorValueKind.allCases {
            bar.meters[kind] = ItemMenuBar.Meter(
                current: current[kind], full: full[kind],
                base: values
                    .baseValue(at: ActorValueIdentity.index(of: kind), on: .player) ?? full[kind]
            )
        }
        bar.capacity = game.perks.modified(
            value(at: ActorValueIdentity.carryWeightIndex) ?? 0, at: .getMaxCarryWeight,
            on: .player, subjects: { PerkEvaluationSubjects(owner: $0) }
        )
        if let index = ActorValueIdentity.index(named: "Voice Points") {
            bar.voicePoints = value(at: index) ?? 0
            bar.fullVoicePoints = values.entry(at: index, on: .player)
                .map { $0.base + $0.permanent } ?? 0
        }
        let souls = ActorValueIdentity.index(named: "Dragon Souls").flatMap(value(at:)) ?? 0
        bar.dragonSouls = WorldNoticeText.countLine(
            ofDragonSouls: Int(souls), texts: game.mapWorld.settingTexts()
        )
    }

    private func value(at index: Int32) -> Float? {
        game.actorValues.runtime?.value(at: index, on: .player)
    }
}
