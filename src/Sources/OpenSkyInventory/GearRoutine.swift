// The one routine that decides what an NPC wears, and the moments that run it: a move
// between the player and a teammate, a script that adds an item or removes a worn one, a new
// outfit, and a bare actor whose cell loads. See
// docs/skyrim/items/inventory-equipment.md#when-the-routine-runs.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface

extension InventoryCoordinator {
    var gearRoutine: GearRoutine {
        GearRoutine(coordinator: self)
    }

    /// Dresses NPCs. The player is never dressed.
    struct GearRoutine {
        let coordinator: InventoryCoordinator
    }
}

extension InventoryCoordinator.GearRoutine {
    /// Takes off what no script locked on, puts the outfit back on, picks a teammate's
    /// armour, then the best weapon of a living actor. An actor that holds no piece of its
    /// outfit gets the whole outfit again.
    func run(on actor: InventoryHolder, isTeammate: Bool) {
        guard let equipment = coordinator.equipment else { return }
        let inventory = equipment.inventory
        let outfit = outfit(of: actor, in: inventory)
        if outfit.allSatisfy({ inventory.count(of: $0, in: actor) == 0 }) {
            for piece in outfit {
                _ = attempt { try inventory.add(piece, count: 1, to: actor) }
            }
        }
        let locked = equipment.removalLocks(on: actor)
        let held = heldGear(of: actor, in: inventory)
        let catalog = inventory.baselines.equipment
        let lockedSlots = locked.reduce(into: BodySlots()) {
            $0.formUnion(catalog.occupancy(of: $1).slots)
        }
        equipment.unequipAll(on: actor, keeping: locked)
        wear(
            isTeammate ? catalog.teammateArmour(held, locked: lockedSlots)
                : wearable(outfit, over: locked, in: catalog, holding: held),
            on: actor
        )
        guard !coordinator.world.isDead(actor.key) else { return }
        wearBestWeapon(on: actor, held: held, equipment: equipment)
    }

    /// The outfit pieces the actor still holds, or none when a locked item that is no part of
    /// the outfit covers a slot of its armour, such as on a horse.
    private func wearable(
        _ outfit: [FormID], over locked: [FormID], in catalog: EquipmentCatalog,
        holding held: [HeldGear]
    ) -> [FormID] {
        let covered = Set(locked).subtracting(outfit).reduce(into: BodySlots()) {
            $0.formUnion(catalog.occupancy(of: $1).slots)
        }
        let isBlocked = outfit.contains {
            !catalog.occupancy(of: $0).slots.isDisjoint(with: covered)
        }
        let carried = Set(held.map(\.id))
        return isBlocked ? [] : outfit.filter(carried.contains)
    }

    /// The best held weapon that fits beside what the actor wears.
    private func wearBestWeapon(
        on actor: InventoryHolder, held: [HeldGear], equipment: EquipmentRuntime
    ) {
        let inventory = equipment.inventory
        var choice: (preference: WeaponPreference?, rule: RaceWeaponRule) = (nil, .any)
        if case let .actor(base) = actor.owner {
            choice = inventory.baselines.weaponChoice(
                ofActor: base, roll: inventory.roll(of: actor)
            )
        }
        let worn = equipment.equipped(on: actor).filter { !equipment.isBound($0) }
        wear(
            inventory.baselines.equipment.weaponPicks(
                worn: worn, held: held, preference: choice.preference, rule: choice.rule
            ),
            on: actor
        )
    }

    private func heldGear(of actor: InventoryHolder, in inventory: InventoryRuntime) -> [HeldGear] {
        InventoryCoordinator.TeammateGearScorer(
            world: coordinator.world, inventory: inventory,
            settings: coordinator.gearScore, teammate: actor
        ).heldGear()
    }

    /// Dresses after `items` left `source` for `destination`, nil for the world. A teammate
    /// that trades with the player runs the routine, and so does an actor whose worn item a
    /// script removed. Another actor only takes its next best weapon.
    /// `wornBefore` is what `source` wore before the move.
    /// - Returns: the actor that dressed again, or nil when nothing ran.
    @discardableResult
    func itemsMoved(
        _ items: [FormID], from source: InventoryHolder, to destination: InventoryHolder?,
        wornBefore: [FormID], removedByScript: Bool = false
    ) -> InventoryHolder? {
        if let teammate = teammate(between: source, and: destination) {
            guard items.contains(where: isTradedGear) else { return nil }
            run(on: teammate, isTeammate: true)
            return teammate
        }
        guard
            source.key != .player, case .actor = source.owner,
            !coordinator.world.isDead(source.key)
        else { return nil }
        if removedByScript, lostWornGear(items, from: source, wornBefore: wornBefore) {
            run(on: source, isTeammate: coordinator.world.isPlayerTeammate(source.key))
            return source
        }
        return rearm(source, after: items) ? source : nil
    }

    /// Dresses a living NPC after a script gave it an item. False when nothing ran.
    func itemAdded(to actor: InventoryHolder) -> Bool {
        guard case .actor = actor.owner, actor.key != .player, !coordinator.world.isDead(actor.key)
        else { return false }
        run(on: actor, isTeammate: coordinator.world.isPlayerTeammate(actor.key))
        return true
    }

    /// An actor out of combat that lost a weapon and has an empty weapon hand takes its best
    /// remaining weapon at once.
    private func rearm(_ actor: InventoryHolder, after items: [FormID]) -> Bool {
        guard let equipment = coordinator.equipment, !coordinator.world.isFighting(actor.key)
        else { return false }
        let catalog = equipment.inventory.baselines
        let worn = equipment.equipped(on: actor)
        guard
            items.contains(where: {
                catalog.items.definition($0)?.family == .weapon && !equipment.isBound($0)
            }),
            !worn.contains(where: {
                catalog.equipment.occupancy(of: $0).hands.contains(.rightHand)
            })
        else { return false }
        wearBestWeapon(
            on: actor, held: heldGear(of: actor, in: equipment.inventory), equipment: equipment
        )
        return equipment.equipped(on: actor) != worn
    }

    /// Dresses each living actor of `keys` that wears nothing, as its 3D is built fresh.
    func dressBare(_ keys: [ReferenceKey]) {
        guard let equipment = coordinator.equipment else { return }
        for key in keys where key != .player && !coordinator.world.isDead(key) {
            guard
                let holder = coordinator.scriptItems.scriptHolder(key),
                case .actor = holder.owner,
                equipment.inventory.hasRuntimeInventory(holder),
                equipment.equipped(on: holder).isEmpty
            else { continue }
            run(on: holder, isTeammate: coordinator.world.isPlayerTeammate(key))
        }
    }

    /// The pieces of the outfit a script set, else of the default outfit.
    func outfit(of actor: InventoryHolder, in inventory: InventoryRuntime) -> [FormID] {
        let roll = inventory.roll(of: actor)
        if let set = inventory.inventory(of: actor).outfit {
            return inventory.baselines.outfitStacks(set, roll: roll)?.map(\.item) ?? []
        }
        return defaultOutfit(of: actor, in: inventory)
    }

    func defaultOutfit(of actor: InventoryHolder, in inventory: InventoryRuntime) -> [FormID] {
        let base: FormID
        switch actor.owner {
        case let .actor(own): base = own
        case .player: base = InventoryBaselineResolver.playerBase
        case .container, .generated: return []
        }
        let roll = inventory.roll(of: actor)
        let baselines = inventory.baselines
        // The starting inventory leaves out a weapon that is part of the actor's skeleton.
        let starting = inventory.baseline(of: actor)
        return baselines.defaultOutfit(ofActor: base, roll: roll)
            .flatMap { baselines.outfitStacks($0, roll: roll) }?.map(\.item)
            .filter { starting.count(of: $0) > 0 } ?? []
    }

    /// Armour, or a weapon that is not bound.
    func isTradedGear(_ item: FormID) -> Bool {
        guard let equipment = coordinator.equipment else { return false }
        return switch equipment.inventory.baselines.items.definition(item)?.family {
        case .armor?: true
        case .weapon?: !equipment.isBound(item)
        default: false
        }
    }

    private func wear(_ pieces: [FormID], on actor: InventoryHolder) {
        for piece in pieces {
            _ = attempt { try coordinator.equipment?.equip(piece, on: actor) }
        }
    }

    /// The living teammate when the player is the other side of the move.
    private func teammate(
        between source: InventoryHolder, and destination: InventoryHolder?
    ) -> InventoryHolder? {
        guard let destination else { return nil }
        let other: InventoryHolder
        if source.key == .player {
            other = destination
        } else if destination.key == .player {
            other = source
        } else {
            return nil
        }
        let world = coordinator.world
        return world.isPlayerTeammate(other.key) && !world.isDead(other.key) ? other : nil
    }

    private func lostWornGear(
        _ items: [FormID], from source: InventoryHolder, wornBefore: [FormID]
    ) -> Bool {
        let worn = coordinator.equipment?.equipped(on: source) ?? []
        return !Set(items).intersection(wornBefore).isSubset(of: worn)
    }
}
