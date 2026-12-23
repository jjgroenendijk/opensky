// The crafting menu at an arcane enchanter: four tabs, the item to destroy, and the
// item, enchantments, and soul gem to combine. A destroy and a make each ask first.
// See docs/opensky/items/enchanting.md#enchanting-menu.

import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyGameData
import OpenSkyMenusInterface

/// The enchanting tabs' rows and what the player chose on them.
struct CraftingMenuEnchanting {
    /// What one row stands for.
    enum Pick {
        case destroy(FormID)
        case item(FormID)
        case base(EnchanterBase)
        case gem(EnchanterGem)
    }

    private(set) var selection = EnchanterSelection()

    func pick(of row: ItemListRow) -> Pick? {
        picks.indices.contains(Int(row.tag)) ? picks[Int(row.tag)] : nil
    }

    /// The choice at the magnitude the slider shows now.
    var shownSelection: EnchanterSelection {
        var shown = selection
        shown.magnitude = slider?.value ?? selection.magnitude
        return shown
    }

    /// The slider the current choice offers, so a new maximum can reset the value.
    private(set) var slider: EnchanterSlider?
    private var sliderRequested = false
    private var picks: [Pick] = []
    private var known: Set<FormID> = []

    /// Disenchant, Item, Enchantment, and Soul Gem, in the game's order. A chosen row
    /// shows as equipped.
    mutating func categories(
        _ choices: EnchanterChoices, texts: GameSettingTexts<EnchantingMenuText>
    ) -> [ItemListCategory] {
        if let item = selection.item, !choices.enchantable.contains(where: { $0.id == item }) {
            selection.item = nil
        }
        if let gem = selection.gem, !choices.gems.contains(gem) {
            selection.gem = nil
        }
        picks = []
        func rows(_ entries: [(pick: Pick, row: ItemListRow)]) -> [ItemListRow] {
            entries.map { entry in
                picks.append(entry.pick)
                var row = entry.row
                row.tag = UInt32(picks.count - 1)
                return row
            }
        }
        func row(_ name: String, chosen: Bool) -> ItemListRow {
            ItemListRow(tag: 0, name: name, isEquipped: chosen)
        }
        known = Set(choices.disenchantable.filter(\.isKnown).map(\.id))
        let destroy = rows(choices.disenchantable.map {
            (.destroy($0.id), row($0.name, chosen: false))
        })
        let items = rows(choices.enchantable.map {
            (.item($0.id), row($0.name, chosen: $0.id == selection.item))
        })
        let bases = rows(choices.enchantments.map {
            (.base($0), row($0.name, chosen: selection.bases.contains($0.key)))
        })
        let gems = rows(choices.gems.map { (.gem($0), row($0.name, chosen: $0 == selection.gem)) })
        return [
            ItemListCategory(label: texts[.disenchant], rows: destroy),
            ItemListCategory(label: texts[.item], rows: items),
            ItemListCategory(label: texts[.enchantment], rows: bases),
            ItemListCategory(label: texts[.soulGem], rows: gems)
        ]
    }

    /// The accept key destroys or chooses the row; the second key makes the item.
    mutating func choose(
        _ row: ItemListRow, alternate: Bool, world: any CraftingMenuWorld,
        changed: @escaping () -> Void
    ) -> String {
        if alternate {
            return make(world: world, changed: changed)
        }
        guard let pick = pick(of: row) else { return "No row" }
        let (before, sliderBefore) = (selection, slider)
        switch pick {
        case let .destroy(item):
            let texts = world.enchanter.enchantingTexts
            guard !known.contains(item) else {
                world.showHUDNotification(texts[.alreadyKnown])
                return texts[.alreadyKnown]
            }
            world.confirm(texts[.confirmDisenchant]) { yes in
                guard yes else { return }
                let answer = world.enchanter.disenchant(item)
                if answer.done {
                    world.inform(answer.text)
                } else {
                    world.showHUDNotification(answer.text)
                }
                changed()
            }
            return "Asked to destroy \(row.name)"
        case let .item(item):
            selection.item = selection.item == item ? nil : item
        case let .base(base):
            if let index = selection.bases.firstIndex(of: base.key) {
                selection.bases.remove(at: index)
            } else {
                selection.bases.append(base.key)
                sliderRequested = true
            }
        case let .gem(gem):
            selection.gem = selection.gem == gem ? nil : gem
        }
        offerSlider(world.enchanter)
        guard lowersToCharge(since: before, enchanter: world.enchanter) else {
            selection = before
            slider = sliderBefore
            sliderRequested = false
            let refusal = world.enchanter.enchantingTexts[.insufficientCharge]
            world.showHUDNotification(refusal)
            return refusal
        }
        return "Chose \(row.name)"
    }

    /// A new enchantment or gem whose use costs more than the charge first drops the
    /// strength to 1. False when that costs too much as well.
    private mutating func lowersToCharge(
        since before: EnchanterSelection, enchanter: any CraftingMenuEnchanter
    ) -> Bool {
        let addsBase = selection.bases.count > before.bases.count
        let addsGem = selection.gem != nil && selection.gem != before.gem
        guard addsBase || addsGem, !enchanter.preview(of: shownSelection).isAffordable else {
            return true
        }
        selection.magnitude = 1
        slider = enchanter.enchantingSlider(selection)
        return enchanter.preview(of: selection).isAffordable
    }

    /// The slider to open now: a base was just chosen and the choice has one.
    mutating func takeSliderRequest() -> EnchanterSlider? {
        defer { sliderRequested = false }
        return sliderRequested ? slider : nil
    }

    /// The movie's slider moved (`accepted` nil) or closed. A move previews the value; a
    /// close keeps the last value shown, and a cancel keeps the value from before. A value
    /// whose use costs more than the charge is refused, and the slider goes back.
    mutating func slide(
        to value: Int, accepted: Bool?, world: any CraftingMenuWorld,
        goBack: (EnchanterSlider) -> Void = { _ in }
    ) -> String {
        guard let current = slider else { return "No slider" }
        let enchanter = world.enchanter
        var probe = selection
        probe.magnitude = min(max(1, accepted == nil ? value : current.value), current.maximum)
        if accepted == true {
            selection = probe
        } else if accepted == nil, !enchanter.preview(of: probe).isAffordable {
            let refusal = enchanter.enchantingTexts[.insufficientCharge]
            world.showHUDNotification(refusal)
            goBack(current)
            return refusal
        }
        slider = enchanter.enchantingSlider(accepted == nil ? probe : selection)
        guard let shown = slider else { return "No slider" }
        return "Magnitude \(shown.value) of \(shown.maximum), \(shown.uses) uses"
    }

    /// When the maximum changes, the chosen value jumps to the new maximum.
    private mutating func offerSlider(_ enchanter: any CraftingMenuEnchanter) {
        let offered = enchanter.enchantingSlider(selection)
        if offered?.maximum != slider?.maximum {
            selection.magnitude = nil
        }
        slider = enchanter.enchantingSlider(selection)
    }

    /// Something is chosen, so leaving asks first.
    var hasChoice: Bool {
        selection.item != nil || selection.gem != nil || !selection.bases.isEmpty
    }

    func isDestroyRow(_ row: ItemListRow) -> Bool {
        guard picks.indices.contains(Int(row.tag)), case .destroy = picks[Int(row.tag)] else {
            return false
        }
        return true
    }

    /// The longest name the game takes on PC (UESP "Skyrim:Enchanting").
    static let nameLimit = 32

    /// Names the item to make. A cancel, an empty name, or a character outside `allowed`
    /// keeps the name from before, with no message (docs/skyrim/items/enchanting.md).
    mutating func rename(_ name: String?, allowed: String? = nil, language: String = "") {
        guard
            let name, SWFFontConfig.accepts(name: name, allowed: allowed, language: language)
        else { return }
        selection.name = String(name.prefix(Self.nameLimit))
    }

    private mutating func make(
        world: any CraftingMenuWorld,
        changed: @escaping () -> Void
    ) -> String {
        if let refusal = world.enchanter.enchantRefusal(selection) {
            world.showHUDNotification(refusal)
            return refusal
        }
        let chosen = selection
        selection = EnchanterSelection()
        slider = nil
        world.confirm(world.enchanter.enchantingTexts[.confirmEnchant]) { yes in
            guard yes else { return }
            let answer = world.enchanter.enchant(chosen)
            if !answer.done {
                world.showHUDNotification(answer.text)
            }
            changed()
        }
        return "Asked to enchant"
    }
}
