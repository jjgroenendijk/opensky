// The item actions of the use key and the Items readout: take, search, drop, and close.

import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyProgressionInterface
public import OpenSkyWorldInterface

extension InventoryCoordinator.ItemActions {
    /// The use key: take a loose item, search a container, harvest a plant, or
    /// use a crafting station. Other actions belong to other domains and pass through.
    public func handleInteraction(_ action: InteractionAction) -> [InventoryCommand] {
        switch action {
        case .take:
            coordinator.note(takeInteractionTarget())
        case .search:
            coordinator.note(openInteractionTargetContainer())
        case .harvest:
            return coordinator.craftingBench.harvestInteractionTarget().commands
        case .use:
            if
                let station = coordinator.world.crosshairInteraction
                    .flatMap(CraftingActivationEvent.init)
            {
                coordinator.craftingBench.openCraftingSession(station)
            }
        default:
            break
        }
        return []
    }

    @discardableResult
    public func takeInteractionTarget() -> ItemActionOutcome {
        guard coordinator.runtime != nil else { return .unavailable }
        guard let interaction = coordinator.world.crosshairInteraction else {
            return .nothingUnderCrosshair(verb: "take")
        }
        return take(interaction)
    }

    /// Takes the item behind `interaction`, such as a book read where it lies.
    @discardableResult
    public func take(_ interaction: PlacedInteraction) -> ItemActionOutcome {
        guard let runtime = coordinator.runtime else { return .unavailable }
        do {
            let outcome = try runtime.take(interaction)
            playSound(of: outcome.item, .pickUp, at: interaction.position)
            coordinator.storyEvents?.reportStoryEvent(.addItem(
                outcome.item, from: nil, owner: storyActor(for: outcome),
                how: outcome.stolen ? .steal : .pickUp
            ))
            return coordinator.note(.took(count: outcome.count, item: interaction.name))
        } catch {
            return coordinator.note(.failed(action: "Take", reason: String(describing: error)))
        }
    }

    /// The actor a stolen item belongs to. An item the player may take names nobody.
    private func storyActor(for outcome: WorldTakeOutcome) -> ReferenceKey? {
        guard outcome.stolen, let owner = outcome.owner else { return nil }
        return coordinator.runtime?.crime?.storyActor(of: owner)
    }

    @discardableResult
    public func openInteractionTargetContainer() -> ItemActionOutcome {
        guard let runtime = coordinator.runtime else { return .unavailable }
        guard let interaction = coordinator.world.crosshairInteraction else {
            return .nothingUnderCrosshair(verb: "search")
        }
        // Closing first keeps one session live and leaves the previous
        // container's `isOpen` false.
        coordinator.session?.close()
        do {
            let opened = try ContainerSession.open(interaction, in: runtime)
            coordinator.session = opened
            coordinator.sessionName = interaction.name
            return coordinator.note(.opened(container: interaction.name, items: opened.totalCount))
        } catch {
            coordinator.session = nil
            coordinator.sessionName = nil
            return coordinator.note(.failed(action: "Search", reason: String(describing: error)))
        }
    }

    @discardableResult
    func closeOpenContainer() -> ItemActionOutcome {
        guard let session = coordinator.session else { return .noContainer }
        session.close()
        coordinator.session = nil
        coordinator.sessionName = nil
        return coordinator.note(.closed)
    }

    /// Drops `item`, or the first carried stack when `item` is nil.
    @discardableResult
    public func dropPlayerItem(_ item: FormID?, count: Int32) -> ItemActionOutcome {
        guard let runtime = coordinator.runtime else { return .unavailable }
        let carried = runtime.inventory.inventory(of: runtime.player).stacks
        guard let target = item ?? carried.first?.item else { return .nothingToDrop }
        guard let placement = coordinator.world.dropPlacement(of: target)
        else { return .noDropCell }
        do {
            let dropped = try runtime.drop(target, count: count, at: placement)
            playSound(of: target, .putDown, at: placement.position)
            coordinator.storyEvents?.reportStoryEvent(.dropItem(target, reference: dropped))
            return coordinator.note(.dropped(count: count, item: coordinator.name(of: target)))
        } catch {
            return coordinator.note(.failed(action: "Drop", reason: String(describing: error)))
        }
    }

    /// The item's pickup or putdown sound (docs/skyrim/formats/item-records.md#item-sounds).
    private func playSound(of item: FormID, _ event: ItemSoundEvent, at position: SIMD3<Float>) {
        guard
            let sound = coordinator.runtime?.inventory.baselines.items.sound(of: item, event)
        else { return }
        coordinator.world.playItemSound(sound, at: position)
    }

    /// A dead actor's drawn weapon falls to `placement`, and its body still offers it.
    /// - Returns: the item dropped, or nil when the actor holds no weapon that can drop.
    @discardableResult
    public func dropWeapon(of holder: InventoryHolder, at placement: DropPlacement) -> FormID? {
        guard let fallen = letGo(of: holder, at: placement) else { return nil }
        coordinator.droppedWeapons[holder.key] = fallen.reference
        return fallen.item
    }

    @discardableResult
    public func dropHeldWeapon(
        of holder: InventoryHolder, at placement: DropPlacement
    ) -> FormID? {
        letGo(of: holder, at: placement)?.item
    }

    /// The weapon in the right hand of `holder` falls to `placement`, out of its inventory.
    /// A weapon flagged `Can't Drop` or embedded stays.
    private func letGo(of holder: InventoryHolder, at placement: DropPlacement)
        -> (item: FormID, reference: ReferenceKey)?
    {
        guard
            let runtime = coordinator.runtime, let equipment = coordinator.equipment,
            let weapon = equipment.equipped(on: holder).first(where: { item in
                equipment.catalog.item(item)?.animationType != nil
                    && equipment.catalog.item(item)?.occupancy.hands.contains(.rightHand) == true
            }),
            runtime.inventory.baselines.items.weapon(weapon)?.flags
                .isDisjoint(with: [.cannotDrop, .embeddedWeapon]) != false,
            let dropped = attempt({
                try dropWorn(weapon, from: holder, at: placement, in: runtime)
            })
        else { return nil }
        return (weapon, dropped)
    }

    /// The first copy is the one in the hand, so it falls and not a spare.
    private func dropWorn(
        _ weapon: FormID, from holder: InventoryHolder, at placement: DropPlacement,
        in runtime: WorldItemRuntime
    ) throws -> ReferenceKey {
        let inventory = runtime.inventory
        let copies = inventory.itemCopies(of: holder)
            .copies(of: weapon, held: inventory.count(of: weapon, in: holder))
        return try inventory.moving(copies.first ?? .plain, of: weapon) {
            try runtime.drop(weapon, count: 1, from: holder, at: placement)
        }
    }
}
