// What the package flags change on the actor: its sneak stance and what its hands hold
// (docs/skyrim/formats/packages.md#flags).

import OpenSkyAIPackages
public import OpenSkyFormatsESM
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension AIPackageActsAdapter {
    public func setPackageActorSneaking(_ actor: ReferenceKey, sneaks: Bool) {
        game.actorGraphWorld.graphs.setSneaking(sneaks, for: actor)
    }

    /// Nil for an act that changes neither the hands nor the look.
    func stanceAction(_ action: PackageAction, actor: ReferenceKey) -> PackageActionResult? {
        switch action {
        case .emptyHands: emptyHands(of: actor)
        case .leaveWeaponsOut: leaveWeaponsOut(of: actor)
        case .equipBestWeapon: equipBestWeapon(of: actor)
        case let .watchIntruder(intruder): speech.watch(intruder, from: actor)
        case let .useWeapon(use): weapon.use(use, by: actor)
        case let .endWeaponUse(use): endWeaponUse(use, by: actor)
        case let .lookAt(target): look(at: target, actor: actor)
        case .endLook: endLook(of: actor)
        default: nil
        }
    }

    private func look(at target: ReferenceKey, actor: ReferenceKey) -> PackageActionResult {
        game.headTracking.setLook(target, in: .actor, for: actor)
        return .done
    }

    private func endLook(of actor: ReferenceKey) -> PackageActionResult {
        game.headTracking.clearLook(.actor, for: actor)
        return .done
    }

    private func endWeaponUse(
        _ use: PackageWeaponUse, by actor: ReferenceKey
    ) -> PackageActionResult {
        weapon.end(use, by: actor)
        return .done
    }

    /// Right hand first, so a two-handed weapon is gone before the left hand is read.
    func leaveWeaponsOut(of actor: ReferenceKey) -> PackageActionResult {
        let items = game.inventory.scriptItems
        for leftHand in [false, true] {
            if case let weapon?? = items.scriptEquippedWeapon(on: actor, leftHand: leftHand) {
                _ = game.inventoryWorld.run(items.scriptUnequipItem(weapon, on: actor))
            }
        }
        return .done
    }

    func emptyHands(of actor: ReferenceKey) -> PackageActionResult {
        _ = leaveWeaponsOut(of: actor)
        let items = game.inventory.scriptItems
        if case let shield?? = items.scriptEquippedShield(on: actor) {
            _ = game.inventoryWorld.run(items.scriptUnequipItem(shield, on: actor))
        }
        return .done
    }

    func equipBestWeapon(of actor: ReferenceKey) -> PackageActionResult {
        guard let loop = game.combat.loop else { return .failed }
        loop.equipBestWeapon(of: actor)
        return .done
    }
}
