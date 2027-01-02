// World item interaction: take a loose item, open a container, drop an item.
// No UI here. Each change is one `WorldStateStore` write: a take adds to the
// inventory and deletes the reference (or resets a spawned one); a drop writes a
// `ReferenceSpawnState`. Inventory arithmetic runs first, so a failure writes
// nothing. See docs/skyrim/world/interaction.md.

import Foundation
public import OpenSkyCrimeInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyQuestsInterface
public import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

/// Failures the world-item layer reports. Inventory arithmetic failures are
/// `InventoryError` and pass straight through; these are the ones about the
/// world rather than about the items.
nonisolated public enum WorldItemError: Error, Equatable {
    /// The activated reference is not in any resident cell's runtime index, so
    /// there is nothing to identify, remove or attribute the change to.
    case unknownReference(FormID)
    /// The activated reference is not a loose item — its interaction action is
    /// something other than `.take`.
    case notTakeable(FormID)
    /// The activated reference is not a container.
    case notAContainer(FormID)
}

/// What one successful take moved.
nonisolated public struct WorldTakeOutcome: Equatable, Sendable {
    /// The base item that entered the inventory.
    public let item: FormID
    /// How many, from the reference's XCNT or its spawned stack count.
    public let count: Int32
    /// Whether the take was theft, which marks the stack stolen. False for an unowned
    /// item and for one this actor may use.
    public let stolen: Bool
    /// Bounty the take accrued, which is zero when nobody saw it, when the
    /// place answers to no crime faction, and whenever the take was not theft.
    public let bounty: Int32
    /// Who owned it where it lay.
    public let owner: ReferenceOwner?

    public init(
        item: FormID,
        count: Int32,
        stolen: Bool = false,
        bounty: Int32 = 0,
        owner: ReferenceOwner? = nil
    ) {
        self.item = item
        self.count = count
        self.stolen = stolen
        self.bounty = bounty
        self.owner = owner
    }
}

/// Takes, drops and container sessions on top of `InventoryRuntime`.
@MainActor
public final class WorldItemRuntime {
    /// `fPlayerDropDistance`: how far in front of the player, at scale 1, an item lands.
    public var dropDistance: Float = 100
    /// The angle the player's last drop left for the next one, in radians. Nil before the
    /// first drop since the player's last update.
    public private(set) var keptDropTurn: Float?

    public let inventory: InventoryRuntime

    /// The weight of one item of a base form, or nil when no item record has it.
    public func weight(of base: FormID) -> Float? {
        let items = inventory.baselines.items
        return items.definition(base) == nil ? nil : items.shownWeight(of: base)
    }

    /// Resident reference index, for resolving an activated FormID to its key and
    /// cell. Weak, because the owner also owns the streamer. It reuses
    /// `PapyrusWorldReferenceSource`, which has the three lookups needed.
    public weak var references: (any PapyrusWorldReferenceSource)?

    /// The player's inventory holder, which is the destination of every take
    /// and the source of every drop.
    public let player = InventoryHolder.player

    /// Where a take asks whether it is theft. Nil without a crime runtime, where
    /// every take is honest.
    public let crime: (any CrimeReporting)?

    public var store: WorldStateStore {
        inventory.store
    }

    public init(
        inventory: InventoryRuntime,
        references: (any PapyrusWorldReferenceSource)? = nil,
        crime: (any CrimeReporting)? = nil
    ) {
        self.inventory = inventory
        self.references = references
        self.crime = crime
        judgeCopiesByCrime()
    }

    /// The same holder for an entry already in hand, so a caller that resolved
    /// one (the nearest-actor lookup) does not resolve it twice.
    func actorHolder(entry: RuntimeReferenceEntry, base: FormID) -> InventoryHolder {
        InventoryHolder(
            key: entry.key,
            owner: .actor(base: base),
            cell: references?.cellLocation(of: entry.key)
        )
    }

    // MARK: - Take

    /// True when taking the item behind `interaction` is theft.
    public func isTheft(_ interaction: PlacedInteraction) -> Bool {
        guard let entry = references?.referenceEntry(formID: interaction.reference) else {
            return false
        }
        return verdict(on: entry.key, item: interaction.base).isTheft
    }

    /// The temper level of an item that lies in the world; 0 for anything else.
    func temperLevel(of interaction: PlacedInteraction) -> Int32 {
        guard
            interaction.action == .take,
            let entry = references?.referenceEntry(formID: interaction.reference)
        else { return 0 }
        return arrivingCopies(of: interaction.base, count: 1, from: entry.key).first?.level ?? 0
    }

    /// Who owns a show-owner container.
    public func shownOwner(of interaction: PlacedInteraction) -> ReferenceOwner? {
        guard
            interaction.action == .search,
            inventory.baselines.items.container(interaction.base)?.flags
                .contains(.showOwner) == true,
            let entry = references?.referenceEntry(formID: interaction.reference)
        else { return nil }
        return crime?.verdict(on: entry.key).owner
    }

    /// Whether the prompt says "Close". A load door always says "Open"
    /// (docs/skyrim/world/doors.md#the-open-state-of-a-load-door).
    public func isOpen(_ interaction: PlacedInteraction) -> Bool {
        guard
            let entry = references?.referenceEntry(formID: interaction.reference),
            entry.placedReference?.teleportDestination == nil
        else { return false }
        return store.component(ReferenceActivationState.self, for: entry.key)?.isOpen ?? false
    }

    /// Moves the item behind `interaction` into the player's inventory and removes
    /// its reference from the world.
    /// - Throws: `WorldItemError.notTakeable`, `WorldItemError.unknownReference`, or
    ///   `InventoryError.countOverflow`. Nothing is written then.
    @discardableResult
    public func take(_ interaction: PlacedInteraction) throws -> WorldTakeOutcome {
        guard interaction.action == .take else {
            throw WorldItemError.notTakeable(interaction.reference)
        }
        guard let entry = references?.referenceEntry(formID: interaction.reference) else {
            throw WorldItemError.unknownReference(interaction.reference)
        }
        let count = Self.stackCount(of: entry)
        // Asked before the item moves, because once it is in the inventory the
        // reference is gone and there is nothing left to ask about.
        let verdict = verdict(on: entry.key, item: interaction.base)
        let copies = owned(
            pickedUpCopies(of: interaction.base, count: count, from: entry.key), after: verdict
        )
        // Without a record to name the owner by, the stack itself is marked.
        let isUnnamed = verdict.isTheft && copies.allSatisfy { $0.owner == nil }
        try inventory.add(
            interaction.base, count: count, to: player, stolen: isUnnamed, copies: copies
        )
        inventory.countPickUp(of: interaction.base, count: count, by: player)
        // Reported before the reference leaves the world, for the reason the
        // verdict is read before the item moves: the crime is located by where
        // the stolen thing stood, and only a resident reference can say where
        // that was.
        let bounty = verdict.isTheft
            ? crime?.reportPickUpTheft(
                of: (interaction.base, count),
                from: entry.key,
                owner: verdict.owner,
                by: .player
            ).gold ?? 0
            : 0
        removeFromWorld(entry.key, cell: references?.cellLocation(of: entry.key))
        return WorldTakeOutcome(
            item: interaction.base,
            count: count,
            stolen: verdict.isTheft,
            bounty: bounty,
            owner: verdict.owner
        )
    }

    /// How many items a use of `interaction` would take.
    func stackCount(of interaction: PlacedInteraction) -> Int32 {
        references?.referenceEntry(formID: interaction.reference).map(Self.stackCount) ?? 1
    }

    /// The gold value of one piece, with its tempering and its enchantment.
    public func value(of interaction: PlacedInteraction) -> Int32? {
        guard let entry = references?.referenceEntry(formID: interaction.reference) else {
            return nil
        }
        let copy = arrivingCopies(of: interaction.base, count: 1, from: entry.key).first
        return inventory.value(of: interaction.base, copy: copy ?? .plain)
    }

    /// How many individual items one placed reference stands for: its XCNT, or
    /// its spawned stack count, or one. A non-positive XCNT — which the format
    /// allows and mods do write — reads as one, because a reference that is
    /// placed in the world is at least one item.
    private static func stackCount(of entry: RuntimeReferenceEntry) -> Int32 {
        guard let reference = entry.placedReference, let count = reference.itemCount else {
            return 1
        }
        return max(1, count)
    }

    /// Takes an object out of the world. A plugin placement gets a
    /// `ReferenceDeletionState`; a spawned object has its whole delta reset, so it
    /// leaves nothing in the next save.
    func removeFromWorld(_ key: ReferenceKey, cell: CellSceneLocation?) {
        if store.component(ReferenceSpawnState.self, for: key) != nil {
            store.reset(key)
            return
        }
        store.reset(ItemCopyState.componentKind, for: key)
        store.set(ReferenceDeletionState.deleted, for: key, in: cell)
    }

    // MARK: - Drop

    /// Removes `count` of `item` from the player and spawns it at `placement`, with its
    /// distinct copies. A stack that was a persistent reference is that reference again.
    /// - Throws: `InventoryError.insufficientCount` when the player holds
    ///   fewer, in which case nothing is written and no key is allocated.
    @discardableResult
    public func drop(
        _ item: FormID,
        count: Int32 = 1,
        at placement: DropPlacement
    ) throws -> ReferenceKey {
        try drop(item, count: count, from: player, at: placement)
    }

    /// `drop(_:count:at:)` from any holder, such as a dead actor's weapon falling.
    @discardableResult
    public func drop(
        _ item: FormID,
        count: Int32 = 1,
        from holder: InventoryHolder,
        at placement: DropPlacement
    ) throws -> ReferenceKey {
        let copies = dropped(
            inventory.leavingCopies(count, of: item, in: holder), by: holder
        )
        try inventory.remove(item, count: count, from: holder)
        let key: ReferenceKey
        if let old = returnedReference(item, count: count, from: copies, at: placement) {
            key = old
        } else {
            key = freeKey(of: copies) ?? store.allocateGeneratedKey()
            spawn(item, count: count, as: key, at: placement)
        }
        noteDropper(holder, of: key)
        if holder == player, let kept = placement.keptTurn {
            keptDropTurn = kept
        }
        // A dropped Legendary sword is still Legendary when picked up again.
        let distinct = ItemCopyState(copies: [item.rawValue: resting(copies, as: key)])
        if !distinct.isEmpty {
            store.set(distinct, for: key, in: placement.location)
        }
        if let text = distinct.copies(of: item, held: count).first?.questText {
            let name = QuestDisplayName(message: text.message, quest: text.quest, run: text.run)
            store.set(name, for: key, in: placement.location)
        }
        return key
    }

    /// The copies a pick-up of `reference` brings, with the health and charge of its record
    /// until play changed them. The reference itself and its quest text data go to its first
    /// copy, since the reference is one item with a count.
    func arrivingCopies(
        of item: FormID, count: Int32, from reference: ReferenceKey
    ) -> [ItemCopy] {
        let state = store.component(ItemCopyState.self, for: reference)
        let name = store.component(QuestDisplayName.self, for: reference)
        var copies = (state ?? ItemCopyState()).copies(of: item, held: count)
        guard !copies.isEmpty else { return [] }
        if state == nil, let details = placedReference(reference)?.details {
            let recorded = ItemCopy(
                level: Tempering.level(condition: details.health ?? 1), charge: details.charge
            )
            copies = Array(repeating: recorded, count: copies.count)
        }
        copies[0].reference = ItemReference(key: reference, count: count)
        copies[0].questText = name.map {
            ItemQuestText(message: $0.message, quest: $0.quest, run: $0.run)
        }
        return copies
    }

    /// `arrivingCopies` with the key their scripts go by. A plugin's reference that is not
    /// persistent can come back at a cell reset, so its scripts leave it for a new key.
    func pickedUpCopies(
        of item: FormID, count: Int32, from reference: ReferenceKey
    ) -> [ItemCopy] {
        var copies = arrivingCopies(of: item, count: count, from: reference)
        let entry = references?.referenceEntry(key: reference)
            ?? references?.pluginPlacement(of: reference)?.entry
        guard
            !copies.isEmpty,
            inventory.scriptedItems.isScripted(item) || entry?.scripts.isEmpty == false
        else { return copies }
        let keepsKey = if case .generated = reference { true } else {
            entry?.isPersistent == true
        }
        let key = copies.compactMap(\.script).first
            ?? (keepsKey ? reference : store.allocateGeneratedKey())
        for index in copies.indices {
            copies[index].script = key
        }
        return copies
    }

    /// The record of a reference in the world, loaded or not.
    func placedReference(_ reference: ReferenceKey) -> PlacedReference? {
        let entry = references?.referenceEntry(key: reference)
            ?? references?.pluginPlacement(of: reference)?.entry
        return entry?.placedReference
    }

    /// The next drop goes straight ahead again.
    public func resetDropFan() {
        keptDropTurn = nil
    }
}
