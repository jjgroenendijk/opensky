// Knowing spells and readying them: the mutation layer over `SpellbookState`,
// writing through `WorldStateStore.set`. Spells are never held, so they do not
// go through `EquipmentRuntime.equip`, which refuses unheld items. Readying a
// spell unequips the weapon or shield in its hand. See
// docs/skyrim/magic/spellcasting.md and docs/skyrim/items/inventory-equipment.md.

import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
public import OpenSkyWorldState

/// Reads and mutates spellbooks on top of a `WorldStateStore`.
@MainActor
public struct SpellbookRuntime: SpellbookAccess {
    public let store: WorldStateStore
    /// Load-order SPEL and SCRL lookup behind every stored key.
    public let spells: SpellStore
    /// EQUP graph the ETYP links resolve through.
    public let equipSlots: EquipSlotStore
    /// The worn-equipment layer, so a readied spell and a weapon cannot claim
    /// the same hand. Nil in a session with no item index, and then readying a
    /// spell arbitrates against other spells only.
    public let equipment: (any EquipmentAccess)?
    /// Hears `INFC`, `CURE`, and `NVPE` when a disease or a voice power comes or goes.
    public weak var storyEvents: (any StoryEventReporting)?

    public init(
        store: WorldStateStore,
        spells: SpellStore,
        equipSlots: EquipSlotStore,
        equipment: (any EquipmentAccess)? = nil
    ) {
        self.store = store
        self.spells = spells
        self.equipSlots = equipSlots
        self.equipment = equipment
    }

    // MARK: - Reading

    /// `holder`'s spellbook, empty when nothing has ever written one.
    public func state(of holder: ActorValueHolder) -> SpellbookState {
        store.component(SpellbookState.self, for: holder.key) ?? SpellbookState()
    }

    func knows(_ spell: ReferenceKey, _ holder: ActorValueHolder) -> Bool {
        state(of: holder).knows(spell)
    }

    /// The record behind a stored key, or nil when this load order no longer
    /// carries it.
    public func record(_ spell: ReferenceKey) -> ResolvedSpell? {
        spells.spell(key: spell)
    }

    /// Every spell `holder` knows that this load order can still resolve, in
    /// key order. A key the load order dropped stays in the component — losing
    /// it would make removing a plugin destroy progress — and is simply absent
    /// from this listing.
    public func knownSpells(of holder: ActorValueHolder) -> [ResolvedSpell] {
        state(of: holder).known.compactMap(record)
    }

    /// What readying `spell` in `hand` would occupy, or nil when it cannot be
    /// readied there at all.
    public func occupancy(of spell: ResolvedSpell, in hand: SpellHand) -> HandSlots? {
        equipSlots
            .handChoice(of: spell.record.equipType, fromPlugin: spell.sourcePlugin)?
            .occupancy(preferring: hand.slots)
    }

    /// Whether readying `spell` puts it in the voice slot, whichever hand was asked.
    public func goesToVoice(_ spell: ResolvedSpell) -> Bool {
        (spell.spellType == .power || spell.spellType == .lesserPower)
            && equipSlots.isVoice(spell.record.equipType, fromPlugin: spell.sourcePlugin)
    }

    // MARK: - Knowing

    /// Teaches `holder` one spell.
    ///
    /// - Returns: true when the spell was not already known.
    @discardableResult
    public func learn(_ spell: ReferenceKey, on holder: ActorValueHolder) -> Bool {
        let learned = write(state(of: holder).learning(spell), for: holder)
        if learned {
            reportStoryEvent(for: spell, actor: holder.key, removed: false)
        }
        return learned
    }

    /// Any actor, as the game sends them from adding or removing a spell
    /// (docs/skyrim/quests/story-manager.md#which-events-the-game-sends).
    private func reportStoryEvent(for spell: ReferenceKey, actor: ReferenceKey, removed: Bool) {
        guard let storyEvents, let type = record(spell)?.spellType else { return }
        let form = StoryEventData.form(of: spell)
        switch (type, removed) {
        case (.disease, _):
            storyEvents.reportStoryEvent(.disease(form, actor: actor, cured: removed))
        case (.voice, false):
            storyEvents.reportStoryEvent(.newVoicePower(actor: actor, power: form))
        default:
            break
        }
    }

    /// Grants the spells the player starts knowing, plus anything `additional`
    /// names — which is where an actor's own `SPLO` list arrives.
    ///
    /// - Returns: how many were not already known.
    @discardableResult
    func grantStartSpells(
        to holder: ActorValueHolder,
        additional: [ReferenceKey] = []
    ) -> Int {
        grant(spells.playerStartSpells.map(\.key) + additional, to: holder)
    }

    /// Teaches a whole list at once, in one write.
    ///
    /// - Returns: how many were not already known.
    @discardableResult
    public func grant(_ list: [ReferenceKey], to holder: ActorValueHolder) -> Int {
        var state = state(of: holder)
        var granted = 0
        for spell in list where !state.knows(spell) {
            state = state.learning(spell)
            granted += 1
        }
        write(state, for: holder)
        return granted
    }

    /// One actor's authored `SPLO` spell list, as runtime keys. A link is kept only
    /// when this load order carries the record, so a dangling entry never becomes a
    /// known spell. A stored known spell is kept even when it stops resolving.
    public func resolve(_ list: [FormID], fromPlugin pluginName: String) -> [ReferenceKey] {
        list.compactMap { spells.resolve($0, fromPlugin: pluginName)?.key }
    }

    /// Removes one spell, and with it any hand that was holding it.
    ///
    /// - Returns: true when the spell was known.
    @discardableResult
    public func forget(_ spell: ReferenceKey, on holder: ActorValueHolder) -> Bool {
        let forgot = write(state(of: holder).forgetting(spell), for: holder)
        if forgot {
            reportStoryEvent(for: spell, actor: holder.key, removed: true)
        }
        return forgot
    }

    // MARK: - Reading a tome

    /// Opens `book` as `holder`: marks it read and teaches its spell the first time
    /// (<https://en.uesp.net/wiki/Skyrim:Books>). No source says the tome leaves the
    /// inventory, so it stays (docs/skyrim/magic/spellcasting.md).
    /// - Returns: what the reading did.
    @discardableResult
    func read(
        book: ReferenceKey,
        teaching spell: ReferenceKey?,
        on holder: ActorValueHolder
    ) -> SpellTomeReading {
        let before = state(of: holder)
        guard !before.hasRead(book) else {
            return SpellTomeReading(taught: false, alreadyRead: true)
        }
        var after = before.markingRead(book)
        var taught = false
        if let spell, spells.spell(key: spell) != nil, !after.knows(spell) {
            after = after.learning(spell)
            taught = true
        }
        write(after, for: holder)
        return SpellTomeReading(taught: taught, alreadyRead: false)
    }

    // MARK: - Readying

    /// Readies `spell` in `hand`, displacing whatever held that hand.
    ///
    /// - Throws: `SpellbookError` when the actor does not know the spell, when
    ///   this load order does not carry it, or when its ETYP cannot put it in
    ///   the requested hand.
    @discardableResult
    public func equip(
        _ spell: ReferenceKey,
        in hand: SpellHand,
        on holder: ActorValueHolder,
        inventory: InventoryHolder? = nil
    ) throws -> SpellEquipChange {
        let state = state(of: holder)
        guard state.knows(spell) else {
            throw SpellbookError.notKnown(spell: spell, actor: holder.key)
        }
        guard let record = record(spell) else {
            throw SpellbookError.unknownSpell(spell: spell)
        }
        guard
            let choice = equipSlots.handChoice(
                of: record.record.equipType,
                fromPlugin: record.sourcePlugin
            ),
            !choice.candidates.isEmpty
        else {
            throw SpellbookError.notHandEquippable(spell: spell)
        }
        guard let hands = choice.occupancy(preferring: hand.slots) else {
            throw SpellbookError.handUnavailable(spell: spell, hand: hand)
        }
        let displacedSpells = Set(SpellHand.allCases.compactMap { candidate in
            hands.contains(candidate.slots) ? state.spell(in: candidate) : nil
        }.filter { $0 != spell })
        let displacedItems = unequipItems(occupying: hands, inventory: inventory)
        write(state.equipping(spell, in: hands), for: holder)
        return SpellEquipChange(
            hands: hands,
            unequippedSpells: displacedSpells.sorted(),
            unequippedItems: displacedItems
        )
    }

    /// Empties `hand` of whatever spell it holds. Emptying a hand that holds no
    /// spell changes nothing and is not an error, matching
    /// `EquipmentRuntime.unequip`.
    ///
    /// - Returns: the spell that was readied there, or nil when there was none.
    @discardableResult
    public func unequip(_ hand: SpellHand, on holder: ActorValueHolder) -> ReferenceKey? {
        let state = state(of: holder)
        guard let spell = state.spell(in: hand) else { return nil }
        write(state.unequipping(hand.slots), for: holder)
        return spell
    }

    /// Empties every hand a worn item holds, so an item equipped after a spell
    /// takes the hand. A no-op without an equipment runtime.
    /// - Returns: the released spells, in key order.
    @discardableResult
    public func releaseHands(
        wornBy inventory: InventoryHolder,
        on holder: ActorValueHolder
    ) -> [ReferenceKey] {
        guard let equipment else { return [] }
        let worn = equipment.heldHands(on: inventory)
        let state = state(of: holder)
        let released = Set(SpellHand.allCases.compactMap { hand in
            worn.contains(hand.slots) ? state.spell(in: hand) : nil
        })
        write(state.unequipping(worn), for: holder)
        return released.sorted()
    }

    // MARK: - Powers

    /// Marks `power` spent on whole game day `day`.
    func spendPower(_ power: ReferenceKey, onDay day: Int32, on holder: ActorValueHolder) {
        write(state(of: holder).spendingPower(power, onDay: day), for: holder)
    }

    // MARK: - Private

    /// Unequips every worn item occupying `hands`, reporting what it took off.
    ///
    /// Empty without an equipment runtime or without an inventory holder to act
    /// on, which is the synthetic-session case: spells then arbitrate against
    /// spells and nothing else, and the readout says so.
    private func unequipItems(
        occupying hands: HandSlots,
        inventory: InventoryHolder?
    ) -> [FormID] {
        guard let equipment, let inventory, !hands.isEmpty else { return [] }
        return equipment.emptyHands(hands, on: inventory).sorted { $0.rawValue < $1.rawValue }
    }

    /// Stores `state`, dropping the whole component once it is empty so an
    /// actor that knows no spells stops being dirty for this slot.
    ///
    /// - Returns: true when the stored state changed.
    @discardableResult
    private func write(_ state: SpellbookState, for holder: ActorValueHolder) -> Bool {
        guard state != self.state(of: holder) else { return false }
        if state.isEmpty {
            store.reset(.spellbook, for: holder.key)
        } else {
            store.set(state, for: holder.key, in: holder.cell)
        }
        return true
    }
}
