// Who owns an item in the world, and what owner a copy gets when it is taken or dropped.
// See docs/skyrim/crime/bounty.md#what-is-a-theft and docs/skyrim/items/dropped-items.md.

import OpenSkyCrimeInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension WorldItemRuntime {
    /// The crime rules judge the owned copies of every inventory from now on.
    func judgeCopiesByCrime() {
        guard let crime else { return }
        inventory.ownership.isForeign = { [weak crime] owner, value in
            crime?.copyVerdict(ownedBy: owner, value: value, by: .player).isTheft ?? false
        }
    }

    /// Whether `actor` taking the `item` that is `reference` would be theft. A dropped copy
    /// goes by its own owner.
    func verdict(
        on reference: ReferenceKey, item: FormID, by actor: ReferenceKey = .player
    ) -> OwnershipVerdict {
        guard let crime else { return .unowned }
        guard
            let copy = store.component(ItemCopyState.self, for: reference)?
                .bestCopy(of: item, held: 1),
            let owner = copy.owner
        else { return crime.verdict(on: reference, item: item, by: actor) }
        guard owner != .nobody else { return .unowned }
        return crime.copyVerdict(
            ownedBy: owner, value: inventory.value(of: item, copy: copy), by: actor
        )
    }

    /// `copies` as a pick-up by the player leaves them: a stolen one has the owner it was
    /// stolen from, and any other has none.
    func owned(_ copies: [ItemCopy], after verdict: OwnershipVerdict) -> [ItemCopy] {
        let owner = verdict.isTheft ? verdict.owner.flatMap { crime?.ownerMark(for: $0) } : nil
        return copies.map { copy in
            var copy = copy
            copy.owner = owner
            return copy
        }
    }

    /// `copies` as a drop by `holder` leaves them. In an owned cell that the dropper may
    /// not be in, a copy without an owner becomes the dropper's.
    func dropped(_ copies: [ItemCopy], by holder: InventoryHolder) -> [ItemCopy] {
        guard
            copies.contains(where: { $0.owner == nil }),
            crime?.isTrespassing(holder.key) == true, let base = holder.actorBase
        else { return copies }
        return copies.map { copy in
            var copy = copy
            copy.owner = copy.owner ?? ItemOwner(form: base, rank: nil)
            return copy
        }
    }

    /// Who owns what `holder` holds: the owner of the reference itself, else the holder. A
    /// container is no owner.
    func ownerOfContents(of holder: InventoryHolder) -> ItemOwner? {
        crime?.ownOwner(of: holder.key)
            ?? holder.actorBase.map { ItemOwner(form: $0, rank: nil) }
    }

    // MARK: - The reference that comes back

    /// Puts a dropped stack back into the world as the reference it was, when that one is
    /// persistent. Nil when the drop needs a new reference.
    func returnedReference(
        _ item: FormID, count: Int32, from copies: [ItemCopy], at placement: DropPlacement
    ) -> ReferenceKey? {
        guard let old = copies.compactMap(\.reference).first, old.count == count else { return nil }
        if case .generated = old.key {
            guard store.component(ReferenceSpawnState.self, for: old.key) == nil else { return nil }
            spawn(item, count: count, as: old.key, at: placement)
            return old.key
        }
        let plugin = references?.pluginPlacement(of: old.key)
        guard
            let entry = plugin?.entry ?? references?.referenceEntry(key: old.key),
            entry.isPersistent, let placed = entry.placedReference, placed.base == item,
            store.component(ReferenceDeletionState.self, for: old.key)?.isDeleted == true
        else { return nil }
        store.reset(ReferenceDeletionState.componentKind, for: old.key)
        store.set(
            ReferenceTransformOverride(placement: placement.transform, scale: placed.scale),
            for: old.key, in: placement.location
        )
        let moved = ReferenceRelocation(
            location: placement.location, worldspace: placement.worldspace
        )
        if let plugin, moved.lands(in: plugin.home, worldspace: plugin.worldspace) {
            store.reset(.relocation, for: old.key)
        } else {
            store.set(moved, for: old.key, in: placement.location)
        }
        return old.key
    }

    /// The key the script instances of `copies` go by, when a new reference can take it.
    func freeKey(of copies: [ItemCopy]) -> ReferenceKey? {
        guard
            let key = copies.compactMap(\.script).first, case .generated = key,
            store.component(ReferenceSpawnState.self, for: key) == nil
        else { return nil }
        return key
    }

    func spawn(
        _ item: FormID, count: Int32, as key: ReferenceKey, at placement: DropPlacement
    ) {
        store.set(
            ReferenceSpawnState(
                base: item, location: placement.location, worldspace: placement.worldspace,
                placement: placement.transform, count: count
            ),
            for: key, in: placement.location
        )
    }

    /// A container's reset deletes the objects it dropped.
    func noteDropper(_ holder: InventoryHolder, of key: ReferenceKey) {
        guard
            case .container = holder.owner,
            var spawn = store.component(ReferenceSpawnState.self, for: key)
        else { return }
        spawn.dropper = holder.key
        store.set(spawn, for: key, in: spawn.location)
    }

    /// The copies a reference in the world holds after a drop. A record with an owner of
    /// its own needs the word that nobody owns it now.
    func resting(_ copies: [ItemCopy], as key: ReferenceKey) -> [ItemCopy] {
        let hasRecordOwner = if case .generated = key {
            false
        } else {
            crime?.ownOwner(of: key) != nil
        }
        return copies.map { copy in
            var copy = copy
            copy.reference = nil
            // Left on a copy whose instances were another reference's, so they can move here.
            copy.script = copy.script == key ? nil : copy.script
            if hasRecordOwner {
                copy.owner = copy.owner ?? .nobody
            }
            return copy
        }
    }
}

extension DropPlacement {
    fileprivate var transform: PlacedReference.Placement {
        PlacedReference.Placement(position: position, rotation: rotation)
    }
}

nonisolated extension InventoryHolder {
    /// The `NPC_` record of an actor, the player's included.
    var actorBase: FormID? {
        switch owner {
        case .player: InventoryBaselineResolver.playerBase
        case let .actor(base): base
        case .container, .generated: nil
        }
    }
}
