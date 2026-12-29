// A commanded follower takes an item or empties a container or body. A take from an
// owner is theft by the player, who gave the order (UESP "Skyrim:Followers", Morality).
// See docs/skyrim/ai/follower-commands.md.

import OpenSkyCrimeInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyInventoryInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension InventoryCoordinator.FollowerTakes {
    /// Moves every stack `key` holds to `follower`. A theft is the player's crime, and the
    /// items get no mark.
    /// True when anything moved.
    public func followerTakeAll(
        from key: ReferenceKey, by follower: ReferenceKey
    ) -> InventoryResult<Bool> {
        guard
            let runtime = coordinator.runtime,
            let source = coordinator.scriptItems.scriptHolder(key),
            let destination = coordinator.scriptItems.scriptHolder(follower)
        else { return InventoryResult(false) }
        var moved = false
        for stack in runtime.inventory.inventory(of: source).stacks {
            let isMoved = move(stack, from: (key, source), to: destination, in: runtime)
            moved = isMoved || moved
        }
        return InventoryResult(moved, commands: moved ? [.equipmentChanged(source)] : [])
    }

    /// Moves one stack to the player's teammate, and reports the theft of it.
    func move(
        _ stack: InventoryStack, from source: (key: ReferenceKey, holder: InventoryHolder),
        to destination: InventoryHolder, in runtime: WorldItemRuntime
    ) -> Bool {
        // Looting a body is no theft.
        let isBody = if case .actor = source.holder.owner {
            true
        } else {
            false
        }
        let verdict: OwnershipVerdict = isBody
            ? .unowned : runtime.crime?.verdict(on: source.key, item: stack.item) ?? .unowned
        let transferred: Void? = attempt {
            try runtime.inventory.transfer(
                stack.item, count: stack.count, from: source.holder, to: destination,
                owners: .cleared
            )
        }
        guard transferred != nil else { return false }
        if verdict.isTheft {
            runtime.crime?.reportTheft(
                of: stack.item, count: stack.count, from: source.key, owner: verdict.owner
            )
        }
        return true
    }

    /// Moves a loose item into `follower`'s inventory and out of the world.
    public func followerPickUp(_ item: ReferenceKey, by follower: ReferenceKey) -> Bool {
        guard
            let runtime = coordinator.runtime,
            let destination = coordinator.scriptItems.scriptHolder(follower),
            let entry = runtime.references?.referenceEntry(key: item),
            let reference = entry.placedReference
        else { return false }
        let count = max(1, reference.itemCount ?? 1)
        let verdict = runtime.verdict(on: item, item: reference.base)
        do {
            try runtime.inventory.add(
                reference.base, count: count, to: destination,
                copies: runtime.arrivingCopies(of: reference.base, count: count, from: item)
                    .map(\.unowned)
            )
        } catch {
            return false
        }
        if verdict.isTheft {
            runtime.crime?.reportTheft(
                of: reference.base, count: count, from: item, owner: verdict.owner
            )
        }
        runtime.removeFromWorld(item, cell: runtime.references?.cellLocation(of: item))
        return true
    }
}
