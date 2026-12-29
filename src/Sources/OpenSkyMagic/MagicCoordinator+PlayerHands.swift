// The player's hands: which hand a scroll, a weapon, or a spell goes to, and what comes back
// when a thing for both hands goes. See docs/skyrim/items/hands.md.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyWorldState

extension MagicCoordinator {
    public var playerHands: PlayerHands {
        PlayerHands(coordinator: self)
    }

    public struct PlayerHands {
        let coordinator: MagicCoordinator
    }
}

// MARK: - Items

extension MagicCoordinator.PlayerHands {
    /// What `press` does with a carried item; nil for an item that takes no hand.
    public func action(for item: FormID, _ press: HandPress) -> HandAction? {
        candidate(for: item).map { HandUseRule.action(press, on: $0, filled: filled) }
    }

    /// The scrolls that are in a hand now.
    public var readiedScrolls: Set<FormID> {
        guard let book, let effects = coordinator.effects?.effects else { return [] }
        return Set(SpellHand.allCases.compactMap { hand in
            let state = book.state(of: .player)
            guard
                let spell = state.spell(in: hand).flatMap(book.record),
                case .scroll = spell.record
            else { return nil }
            return effects.loadOrderFormID(spell.id)
        })
    }

    /// Carries out `action` when `item` is a scroll. The line to show, or nil for another item.
    public func useScroll(_ item: FormID, _ action: HandAction) -> String? {
        guard let scroll = scroll(item), let book else { return nil }
        switch action {
        case let .ready(hands):
            let others = book.state(of: .player).hands(of: scroll.key).subtracting(hands)
            // One copy is never in both hands, unless its slot takes both.
            if copies(of: item) < 2 {
                empty(others)
            }
            return ready(scroll, in: hands)
        case let .takeOff(hands):
            empty(hands)
            settle()
            return "Put away \(scroll.displayName)."
        case .nothing: return ""
        }
    }

    public func clear(_ hands: HandSlots) {
        empty(hands)
        coordinator.world.equipment?.emptyHands(hands, on: .player)
        coordinator.weaponEnchantments.equipmentChanged(on: .player)
    }

    private func candidate(for item: FormID) -> HandCandidate? {
        guard let inventory = coordinator.world.inventory else { return nil }
        if let scroll = scroll(item), let slot = book?.handChoice(of: scroll) {
            return candidate(.scroll, slot: slot, held: hands(of: scroll.key), item: item)
        }
        guard let equipment = coordinator.world.equipment else { return nil }
        let hands = equipment.occupancy(of: item).hands
        guard !hands.isEmpty else { return nil }
        let held = equipment.hands(of: item, on: .player)
        guard let weapon = inventory.baselines.items.weapon(item), hands != .bothHands else {
            return candidate(.fixed, slot: .fixed(hands), held: held, item: item)
        }
        return candidate(.oneHanded, slot: weaponSlot(weapon), held: held, item: item)
    }

    private func candidate(
        _ kind: HandCandidate.Kind, slot: EquipSlotHandChoice, held: HandSlots, item: FormID
    ) -> HandCandidate {
        var candidate = HandCandidate(kind: kind, slot: slot)
        candidate.held = held
        candidate.copies = copies(of: item)
        return candidate
    }

    /// A weapon for the right hand goes in either hand when the race holds two weapons.
    private func weaponSlot(_ weapon: Weapon) -> EquipSlotHandChoice {
        let own = coordinator.caster?.spellbook.equipSlots.handChoice(
            of: weapon.equipType, fromPlugin: FormIDResolver.loadOrderSpaceName
        )
        if case .choice = own {
            return own ?? .choice(.rightHand)
        }
        let races = coordinator.spellBaselines?.races ?? [:]
        let race = coordinator.world.playerRace.flatMap { races[$0.rawValue] }
        return .choice(race?.flags.contains(.canDualWield) == true ? .bothHands : .rightHand)
    }

    private func scroll(_ item: FormID) -> ResolvedSpell? {
        guard
            let spell = book?.spells.resolve(item, fromPlugin: FormIDResolver.loadOrderSpaceName),
            case .scroll = spell.record
        else { return nil }
        return spell
    }

    private func copies(of item: FormID) -> Int32 {
        coordinator.world.inventory?.count(of: item, in: .player) ?? 0
    }
}

// MARK: - Spells

extension MagicCoordinator.PlayerHands {
    /// Readies or takes off a known spell or power, as `press` asks.
    func use(_ spell: ResolvedSpell, _ press: HandPress) -> CastingActionOutcome {
        guard let book else { return .unavailable }
        if book.goesToVoice(spell) {
            return usePower(spell, press)
        }
        guard let slot = book.handChoice(of: spell) else {
            return .readyFailed(
                spell: spell.displayName,
                reason: String(describing: SpellbookError.notHandEquippable(spell: spell.key))
            )
        }
        var candidate = HandCandidate(kind: .spell, slot: slot)
        candidate.held = hands(of: spell.key)
        switch HandUseRule.action(press, on: candidate, filled: filled) {
        case let .ready(hands): return readied(spell, in: hands)
        case let .takeOff(hands):
            empty(hands)
            settle()
            return .putAway(spell: spell.displayName)
        case .nothing: return .idle
        }
    }

    /// One press readies a power, and the next one takes it off. A hotkey never does.
    private func usePower(_ power: ResolvedSpell, _ press: HandPress) -> CastingActionOutcome {
        guard coordinator.world.shoutKnowledge.equippedPower == power.key else {
            return coordinator.shoutVoice.equipPower(power)
        }
        guard press != .hotkey else { return .idle }
        coordinator.world.changeShoutKnowledge(.clearVoice)
        return .putAway(spell: power.displayName)
    }

    private func ready(_ spell: ResolvedSpell, in hands: HandSlots) -> String {
        coordinator.recordCasting(readied(spell, in: hands)).text
    }

    /// A slot for both hands ignores the asked one.
    private func readied(_ spell: ResolvedSpell, in hands: HandSlots) -> CastingActionOutcome {
        guard let book else { return .unavailable }
        do {
            let change = try book.equip(
                spell.key, in: hands.contains(.rightHand) ? .right : .left, on: .player,
                inventory: coordinator.world.inventory == nil ? nil : .player
            )
            settle()
            return .readied(
                change, spell: spell.displayName,
                unequipped: change.unequippedItems.map(coordinator.world.itemName)
            )
        } catch {
            return .readyFailed(spell: spell.displayName, reason: String(describing: error))
        }
    }

    private func empty(_ hands: HandSlots) {
        for hand in SpellHand.allCases where hands.contains(hand.slots) {
            book?.unequip(hand, on: .player)
        }
    }

    private func hands(of spell: ReferenceKey) -> HandSlots {
        book?.state(of: .player).hands(of: spell) ?? []
    }

    private var book: SpellbookRuntime? {
        coordinator.caster?.spellbook
    }

    /// Every hand that holds an item or a spell.
    private var filled: HandSlots {
        let forms = forms(of: .player)
        var hands = HandSlots()
        if forms.left != nil {
            hands.insert(.leftHand)
        }
        if forms.right != nil {
            hands.insert(.rightHand)
        }
        return hands
    }
}

// MARK: - Memory

extension MagicCoordinator.PlayerHands {
    /// Matches the player's hand memory to the hands, and gives back what it remembers. Every
    /// change of the hands ends here, and each frame checks once more for one that did not.
    public func settle() {
        guard let book else { return }
        let state = memory(of: .player)
        let now = forms(of: .player)
        guard state.seen != now else { return }
        let result = HandMemoryRule.settle(state, now: now, leftIsShield: isShield(now.left))
        store(result.state, for: .player)
        guard !result.back.isEmpty else { return }
        let changedItems = giveBack(result.back, to: .player, using: book)
        var settled = memory(of: .player)
        settled.seen = forms(of: .player)
        store(settled, for: .player)
        if changedItems {
            coordinator.weaponEnchantments.equipmentChanged(on: .player)
        }
    }

    /// What each hand of `holder` holds.
    func forms(of holder: ActorValueHolder) -> HeldForms {
        var forms = HeldForms()
        if let book {
            let state = book.state(of: holder)
            forms.left = state.leftHand.map(HeldForm.spell)
            forms.right = state.rightHand.map(HeldForm.spell)
            forms.fillsBoth = state.leftHand.flatMap(book.record).map(book.takesBothHands) ?? false
        }
        guard let equipment = coordinator.world.equipment else { return forms }
        let owner = InventoryHolder(actor: holder)
        for item in equipment.equipped(on: owner) {
            let hands = equipment.hands(of: item, on: owner)
            if hands.contains(.leftHand) {
                forms.left = .item(item)
            }
            if hands.contains(.rightHand) {
                forms.right = .item(item)
            }
            if equipment.occupancy(of: item).hands == .bothHands {
                forms.fillsBoth = true
            }
        }
        return forms
    }

    /// Puts `forms` back in their hands. An item needs a copy that is not worn. True when an
    /// item went back on.
    func giveBack(
        _ forms: HeldForms, to holder: ActorValueHolder, using book: SpellbookRuntime
    ) -> Bool {
        var changedItems = false
        for (form, hand) in [(forms.left, SpellHand.left), (forms.right, .right)] {
            switch form {
            case let .item(item): changedItems = giveBack(item, to: holder, hand) || changedItems
            case let .spell(spell):
                guard hasSpareCopy(of: spell, holder, book) else { continue }
                attempt {
                    try book.equip(
                        spell, in: hand, on: holder, inventory: InventoryHolder(actor: holder)
                    )
                }
            case nil: continue
            }
        }
        return changedItems
    }

    private func giveBack(
        _ item: FormID, to holder: ActorValueHolder, _ hand: SpellHand
    ) -> Bool {
        let owner = InventoryHolder(actor: holder)
        guard
            let equipment = coordinator.world.equipment,
            let inventory = coordinator.world.inventory
        else { return false }
        let hands = equipment.hands(of: item, on: owner)
        let isPair = hands == .bothHands && equipment.occupancy(of: item).hands != .bothHands
        let worn: Int32 = isPair ? 2 : (hands.isEmpty ? 0 : 1)
        guard inventory.count(of: item, in: owner) > worn else { return false }
        return attempt { try equipment.equip(item, on: owner, hand: hand.slots) }?.changed == true
    }

    /// A spell needs no copy; a scroll needs one that no hand holds.
    private func hasSpareCopy(
        of spell: ReferenceKey, _ holder: ActorValueHolder, _ book: SpellbookRuntime
    ) -> Bool {
        guard let record = book.record(spell), case .scroll = record.record else { return true }
        guard
            let item = coordinator.effects?.effects.loadOrderFormID(record.id),
            let inventory = coordinator.world.inventory
        else { return false }
        let state = book.state(of: holder)
        let worn = SpellHand.allCases.count { state.spell(in: $0) == spell }
        return inventory.count(of: item, in: InventoryHolder(actor: holder)) > worn
    }

    private func isShield(_ form: HeldForm?) -> Bool {
        guard case let .item(item) = form else { return false }
        return coordinator.world.equipment?.occupancy(of: item).slots.contains(.shield) == true
    }

    func memory(of holder: ActorValueHolder) -> HandMemoryState {
        book?.store.component(HandMemoryState.self, for: holder.key) ?? HandMemoryState()
    }

    func store(_ state: HandMemoryState, for holder: ActorValueHolder) {
        book?.store.set(state, for: holder.key, in: holder.cell)
    }
}

// MARK: - Beast forms and bound weapons

extension MagicCoordinator.PlayerHands {
    /// The race the werewolf and the vampire lord take puts the readied spells and the memory
    /// aside, and leaving it brings them back.
    func raceChanged(from old: FormID, to new: FormID) {
        let races = coordinator.spellBaselines?.races ?? [:]
        let wasBeast = BeastRace.isBeast(races[old.rawValue]?.editorID)
        let isBeast = BeastRace.isBeast(races[new.rawValue]?.editorID)
        guard wasBeast != isBeast, let book else { return }
        var state = memory(of: .player)
        let spells = book.state(of: .player)
        empty(.bothHands)
        if isBeast {
            state.aside = HandsAside(
                left: spells.leftHand, right: spells.rightHand, remembered: state.remembered
            )
            state.remembered = HeldForms()
        } else if let aside = state.aside {
            state.aside = nil
            state.remembered = aside.remembered
            let forms = HeldForms(
                left: aside.left.map(HeldForm.spell), right: aside.right.map(HeldForm.spell)
            )
            _ = giveBack(forms, to: .player, using: book)
        }
        state.seen = forms(of: .player)
        store(state, for: .player)
    }

    /// A bound weapon for one hand keeps what it replaced, for the end of its effect.
    func boundWeaponReplaced(_ before: HeldForms, on holder: ActorValueHolder) {
        let now = forms(of: holder)
        guard !now.fillsBoth, !before.fillsBoth else { return }
        var state = memory(of: holder)
        state.underBound = HeldForms(
            left: before.left == now.left ? nil : before.left,
            right: before.right == now.right ? nil : before.right
        )
        store(state, for: holder)
    }

    func boundWeaponEnded(on holder: ActorValueHolder) {
        var state = memory(of: holder)
        guard let book, !state.underBound.isEmpty else { return }
        var back = state.underBound
        let now = forms(of: holder)
        if now.left != nil {
            back.left = nil
        }
        if now.right != nil {
            back.right = nil
        }
        state.underBound = HeldForms()
        store(state, for: holder)
        _ = giveBack(back, to: holder, using: book)
    }
}

/// The races of the two forms that put the readied spells aside.
nonisolated enum BeastRace {
    private static let names: Set = ["werewolfbeastrace", "dlc1vampirebeastrace"]

    static func isBeast(_ editorID: String?) -> Bool {
        editorID.map { names.contains($0.lowercased()) } ?? false
    }
}
