// A fighter takes a weapon it walked to. Nobody reports it: the weapon keeps its owner, or
// loses it when the fighter may take it. A teammate steals for the player
// (docs/skyrim/combat/weapon-pickup.md#owned-weapons).

import OpenSkyCrimeInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyInventoryInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension InventoryCoordinator.FollowerTakes {
    public func fighterTake(
        _ item: FormID, from reference: ReferenceKey, by fighter: ReferenceKey, asTeammate: Bool
    ) -> InventoryResult<Bool> {
        guard
            let runtime = coordinator.runtime,
            let destination = coordinator.scriptItems.scriptHolder(fighter)
        else { return InventoryResult(false) }
        if
            let placed = runtime.references?.referenceEntry(key: reference)?.placedReference,
            placed.base == item
        {
            return InventoryResult(
                asTeammate
                    ? followerPickUp(reference, by: fighter)
                    : takeLoose(placed, reference: reference, to: destination, in: runtime)
            )
        }
        guard let source = coordinator.scriptItems.scriptHolder(reference) else {
            return InventoryResult(false)
        }
        let count = runtime.inventory.count(of: item, in: source)
        guard count > 0 else { return InventoryResult(false) }
        if asTeammate {
            let stack = InventoryStack(item: item, count: count)
            let moved = move(stack, from: (reference, source), to: destination, in: runtime)
            return InventoryResult(moved, commands: moved ? [.equipmentChanged(source)] : [])
        }
        var owners = ItemMoveOwners.cleared
        if case .container = source.owner {
            let verdict = runtime.verdict(on: reference, item: item, by: fighter)
            if verdict.isTheft {
                owners = .stolen(from: verdict.owner.flatMap { runtime.crime?.ownerMark(for: $0) })
            }
        }
        let moved: Void? = attempt {
            try runtime.inventory.transfer(
                item, count: count, from: source, to: destination, owners: owners
            )
        }
        return InventoryResult(
            moved != nil, commands: moved != nil ? [.equipmentChanged(source)] : []
        )
    }

    private func takeLoose(
        _ placed: PlacedReference, reference: ReferenceKey, to destination: InventoryHolder,
        in runtime: WorldItemRuntime
    ) -> Bool {
        let item = placed.base
        let count = max(1, placed.itemCount ?? 1)
        let verdict = runtime.verdict(on: reference, item: item, by: destination.key)
        let copies = runtime.owned(
            runtime.pickedUpCopies(of: item, count: count, from: reference), after: verdict
        )
        let added: Void? = attempt {
            try runtime.inventory.add(item, count: count, to: destination, copies: copies)
        }
        guard added != nil else { return false }
        runtime.removeFromWorld(
            reference, cell: runtime.references?.cellLocation(of: reference)
        )
        return true
    }
}
