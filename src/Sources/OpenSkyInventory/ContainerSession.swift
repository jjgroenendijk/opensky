// A live handle on one container reference. `contents` is read through
// `InventoryRuntime` on every call, so a script that empties the chest shows at
// once. Every move goes through `InventoryRuntime.transfer`, which writes nothing
// when it fails, so item totals are conserved. See docs/skyrim/world/interaction.md.

import Foundation
public import OpenSkyCrimeInterface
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

    /// What this session took as a theft.
    private(set) var stolenItems: Set<FormID> = []

    private let runtime: WorldItemRuntime

    private var inventory: InventoryRuntime {
        runtime.inventory
    }

    public init(runtime: WorldItemRuntime, container: InventoryHolder) {
        self.runtime = runtime
        self.container = container
        player = runtime.player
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

    /// Whether taking from this container is theft, and from whom. Not cached, so
    /// a key handed over while the chest is open changes the answer.
    var ownership: OwnershipVerdict {
        runtime.crime?.verdict(on: container.key) ?? .unowned
    }

    /// The actor that owns the container, for the story events: a placed actor's own
    /// inventory, else the `NPC_` base that `XOWN` names. A faction owner names none.
    public var actorOwner: ReferenceKey? {
        if case .actor = container.owner {
            return container.key
        }
        guard case let .actor(base)? = ownership.owner else { return nil }
        return base
    }

    /// Whether taking `item` is theft. A friend's allowance can cover a cheap item.
    public func ownership(of item: FormID) -> OwnershipVerdict {
        runtime.crime?.verdict(on: container.key, item: item) ?? .unowned
    }

    /// Moves `count` of `item` to the player. Taking from an owned container marks
    /// the goods stolen and reports the crime (<https://en.uesp.net/wiki/Skyrim:Crime>).
    /// So does taking an item that has an owner of its own.
    /// Returns the bounty; throws `InventoryError.insufficientCount`, writing nothing.
    @discardableResult
    public func take(_ item: FormID, count: Int32 = 1) throws -> Int32 {
        let verdict = ownership(of: item)
        guard !verdict.isTheft else {
            return try steal(item, count: count, from: verdict.owner)
        }
        var bounty: Int32 = 0
        var honest = count
        for stolen in ownedCopies(count, of: item) {
            bounty += try inventory.moving(stolen.copy, of: item) {
                try steal(item, count: stolen.count, from: stolen.owner)
            }
            honest -= stolen.count
        }
        guard honest != 0 || count == 0 else { return bounty }
        try inventory.transfer(item, count: honest, from: container, to: player)
        inventory.countPickUp(of: item, count: honest, by: player)
        return bounty
    }

    private func steal(
        _ item: FormID, count: Int32, from owner: ReferenceOwner?
    ) throws -> Int32 {
        try inventory.transfer(
            item, count: count, from: container, to: player, markingStolen: true
        )
        inventory.countPickUp(of: item, count: count, by: player)
        stolenItems.insert(item)
        return runtime.crime?.reportTheft(
            of: item, count: count, from: container.key, owner: owner
        ).gold ?? 0
    }

    private struct OwnedCopies {
        let copy: ItemCopy
        var count: Int32
        let owner: ReferenceOwner?
    }

    /// The copies among the next `count` of `item` that would be stolen from their own owner.
    private func ownedCopies(_ count: Int32, of item: FormID) -> [OwnedCopies] {
        guard
            case .container = container.owner, let crime = runtime.crime,
            inventory.count(of: item, in: container) >= count
        else { return [] }
        var result: [OwnedCopies] = []
        for copy in inventory.leavingCopies(count, of: item, in: container) {
            guard let owner = copy.owner else { continue }
            if let index = result.firstIndex(where: { $0.copy.kind == copy.kind }) {
                result[index].count += 1
                continue
            }
            let verdict = crime.copyVerdict(ownedBy: owner, item: item, by: .player)
            if verdict.isTheft {
                result.append(OwnedCopies(copy: copy, count: 1, owner: verdict.owner))
            }
        }
        return result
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
