// A live handle on one container reference. `contents` is read through
// `InventoryRuntime` on every call, so a script that empties the chest shows at
// once. Every move goes through `InventoryRuntime.transfer`, which writes nothing
// when it fails, so item totals are conserved. See docs/skyrim/world/interaction.md.

import Foundation
import OpenSkyCrimeInterface
public import OpenSkyFormatsESM
public import OpenSkyInventoryInterface
import OpenSkyQuestsInterface
public import OpenSkyWorldInterface
import OpenSkyWorldState

/// A live transfer session between one container and the player.
@MainActor
public final class ContainerSession {
    /// The container being searched.
    public let container: InventoryHolder
    /// Whoever is doing the searching, which is the player today.
    public let player: InventoryHolder

    /// Whether taking from the container is a theft, and from whom, tested once when it
    /// opens (docs/skyrim/crime/bounty.md#what-is-a-theft).
    let ownership: OwnershipVerdict

    /// What was taken as a theft and not reported yet.
    private(set) var stolenStacks: [StolenStack] = []

    private let runtime: WorldItemRuntime

    private var inventory: InventoryRuntime {
        runtime.inventory
    }

    public init(runtime: WorldItemRuntime, container: InventoryHolder) {
        self.runtime = runtime
        self.container = container
        player = runtime.player
        // The same question as the prompt's "Steal From".
        let base: FormID? = if case let .container(base) = container.owner {
            base
        } else {
            nil
        }
        ownership = runtime.crime?.verdict(on: container.key, item: base, by: .player) ?? .unowned
    }

    // MARK: - Reading

    /// What the container holds right now: its runtime inventory when anything
    /// has touched it, its re-derived CNTO baseline when nothing has.
    public var contents: [InventoryStack] {
        inventory.inventory(of: container).stacks
    }

    /// Total number of individual items in the container.
    public var totalCount: Int {
        inventory.inventory(of: container).totalCount
    }

    var isEmpty: Bool {
        contents.isEmpty
    }

    /// Whether the store currently reads this container as open.
    var isOpen: Bool {
        runtime.store.component(ReferenceActivationState.self, for: container.key)?.isOpen ?? false
    }

    // MARK: - Transfers

    /// Moves `count` of `item` to the player. Taking from an owned container is a theft, and
    /// the copies get its owner as their mark. In a container the player may use, or a dead
    /// body, nothing is a theft, an owned item included.
    /// Throws `InventoryError.insufficientCount`, writing nothing.
    public func take(_ item: FormID, count: Int32 = 1) throws {
        let isTheft = ownership.isTheft
        let owner = ownership.owner.flatMap { runtime.crime?.ownerMark(for: $0) }
        let copies = inventory.leavingCopies(count, of: item, in: container)
        try inventory.transfer(
            item, count: count, from: container, to: player,
            owners: isTheft ? .stolen(from: owner) : .kept
        )
        inventory.countPickUp(of: item, count: count, by: player)
        if isTheft {
            let valued = copies.count {
                $0.owner == nil || $0.owner == .nobody || $0.owner?.form == owner?.form
            }
            stolenStacks.append(StolenStack(
                item: item, count: count, valuedCount: Int32(valued)
            ))
        }
    }

    /// Reports everything taken so far as one theft. An item that was put back still counts.
    /// - Returns: the bounty.
    @discardableResult
    func reportTheft() -> Int32 {
        guard !stolenStacks.isEmpty else { return 0 }
        let stolen = stolenStacks
        stolenStacks = []
        return runtime.crime?.reportContainerTheft(
            of: stolen, from: container.key, owner: ownership.owner, by: .player
        ).gold ?? 0
    }

    /// Moves every stack to the player. Not atomic across stacks: only a count
    /// overflow can stop it, and a half-emptied chest beats a refusal.
    /// - Returns: the stacks that moved, in order.
    @discardableResult
    public func takeAll() throws -> [InventoryStack] {
        let moving = contents
        for stack in moving {
            try take(stack.item, count: stack.count)
        }
        return moving
    }

    /// Moves `count` of `item` from the player into the container.
    ///
    /// - Throws: `InventoryError.insufficientCount` when the player holds
    ///   fewer, which writes nothing.
    func deposit(_ item: FormID, count: Int32 = 1) throws {
        try inventory.transfer(item, count: count, from: player, to: container)
    }

    // MARK: - Open state

    /// Records the container's open state. Set, not toggled: a door toggles once per
    /// swing, but a container stays open for the life of the session.
    public func setOpen(_ open: Bool) {
        let current = runtime.store
            .component(ReferenceActivationState.self, for: container.key)
            ?? .untouched
        guard current.isOpen != open else { return }
        runtime.store.set(
            ReferenceActivationState(
                activationCount: open ? current.activationCount &+ 1 : current.activationCount,
                isOpen: open,
                lastActivator: open ? .player : current.lastActivator
            ),
            for: container.key,
            in: container.cell
        )
    }

    /// Ends the session. Idempotent, so a caller that closes twice — a menu
    /// dismissed and then torn down — writes once.
    public func close() {
        reportTheft()
        setOpen(false)
    }

    /// Opens a transfer session on the container behind `interaction`, and records
    /// the opening in `ReferenceActivationState` so scripts can see it.
    /// - Throws: `WorldItemError.notAContainer`, `WorldItemError.unknownReference`.
    public static func open(
        _ interaction: PlacedInteraction,
        in runtime: WorldItemRuntime
    ) throws -> ContainerSession {
        guard interaction.action == .search else {
            throw WorldItemError.notAContainer(interaction.reference)
        }
        guard let entry = runtime.references?.referenceEntry(formID: interaction.reference) else {
            throw WorldItemError.unknownReference(interaction.reference)
        }
        let session = ContainerSession(
            runtime: runtime,
            container: InventoryHolder(
                key: entry.key,
                owner: .container(base: interaction.base),
                cell: runtime.references?.cellLocation(of: entry.key)
            )
        )
        session.setOpen(true)
        runtime.store.incrementMiscStat("Chests Looted")
        return session
    }
}
