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
        case .equipBestWeapon: equipBestWeapon(of: actor)
        case let .watchIntruder(intruder): speech.watch(intruder, from: actor)
        default: nil
        }
    }

    /// Right hand first, so a two-handed weapon is gone before the left hand is read.
    func emptyHands(of actor: ReferenceKey) -> PackageActionResult {
        let items = game.inventory.scriptItems
        for leftHand in [false, true] {
            if case let weapon?? = items.scriptEquippedWeapon(on: actor, leftHand: leftHand) {
                _ = items.scriptUnequipItem(weapon, on: actor)
            }
        }
        if case let shield?? = items.scriptEquippedShield(on: actor) {
            _ = items.scriptUnequipItem(shield, on: actor)
        }
        return .done
    }

    func equipBestWeapon(of actor: ReferenceKey) -> PackageActionResult {
        guard let loop = game.combat.loop else { return .failed }
        loop.equipBestWeapon(of: actor)
        return .done
    }
}
