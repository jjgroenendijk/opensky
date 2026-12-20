// Weapon poison: using a poison puts it on the wielded copy of the weapon in the right
// hand, for as many hits as Mod Poison Dose Count gives. The hit side lives in the magic feature.
// CK wiki "Perk Entry Point": <https://ck.uesp.net/wiki/Perk_Entry_Point>.
// See docs/skyrim/items/alchemy.md.

import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyWorldState

extension InventoryCoordinator.Consumables {
    /// The poison on the copy of `weapon` the player wields, which is the best copy.
    public func playerPoison(on weapon: FormID) -> WeaponPoison? {
        guard let runtime = coordinator.runtime else { return nil }
        return runtime.inventory.copies(of: weapon, in: runtime.player).first?.poison
    }

    /// Whether `item` is an `ALCH` with the Poison flag, which a use puts on a weapon.
    public func isPoison(_ item: FormID) -> Bool {
        coordinator.runtime?.inventory.baselines.items.ingestibles[item.rawValue]?.flags
            .contains(.poison) == true
    }

    /// The weapon the player holds in the right hand, or nil with none drawn.
    public var poisonableWeapon: FormID? {
        guard
            let runtime = coordinator.runtime,
            let equipment = coordinator.equipment else { return nil }
        let items = runtime.inventory.baselines.items
        let weapons = equipment.equipped(on: runtime.player).filter { items.weapon($0) != nil }
        return weapons.first { equipment.occupancy(of: $0).hands.contains(.rightHand) }
            ?? weapons.first
    }

    /// The question before `poison` goes on the weapon, or nil when `applyPoison` would
    /// refuse it, so the refusal shows at once.
    public func poisonQuestion(_ poison: FormID, texts: GameSettingTexts<PoisonText>) -> String? {
        guard
            let runtime = coordinator.runtime, isPoison(poison),
            let weapon = poisonableWeapon,
            playerPoison(on: weapon) == nil,
            runtime.inventory.count(of: poison, in: runtime.player) > 0
        else { return nil }
        let type = runtime.inventory.baselines.items.weapon(weapon)?.animationType
        guard type != .staff else { return nil }
        return PoisonQuestion.text(
            isRanged: type == .bow || type == .crossbow,
            weapon: coordinator.name(of: weapon), poison: coordinator.name(of: poison), texts: texts
        )
    }

    /// Uses one `poison` on the right-hand weapon. A staff, or a weapon that still carries a
    /// poison, refuses it, as `sPoisonUnableToPoison` and `sPoisonAlreadyPoisonedMessage` say.
    @discardableResult
    public func applyPoison(_ poison: FormID) -> AlchemyActionOutcome {
        guard let runtime = coordinator.runtime
        else { return coordinator.alchemyLab.noteAlchemy(.unavailable) }
        let poisonName = coordinator.name(of: poison)
        guard isPoison(poison)
        else { return coordinator.alchemyLab.noteAlchemy(.notAPoison(poisonName)) }
        guard let weapon = poisonableWeapon
        else { return coordinator.alchemyLab.noteAlchemy(.noWeapon) }
        if runtime.inventory.baselines.items.weapon(weapon)?.animationType == .staff {
            return coordinator.alchemyLab.noteAlchemy(.cannotPoison)
        }
        if playerPoison(on: weapon) != nil {
            return coordinator.alchemyLab.noteAlchemy(.alreadyPoisoned)
        }
        do {
            try runtime.inventory.remove(poison, count: 1, from: runtime.player)
        } catch {
            return coordinator.alchemyLab.noteAlchemy(.noneCarried(poisonName))
        }
        runtime.store.incrementMiscStat("Poisons Used")
        let doses = poisonDoses(of: poison)
        runtime.inventory.editCopy(
            of: weapon, in: runtime.player, where: { _ in true },
            { $0.poison = WeaponPoison(poison: poison, doses: doses) }
        )
        return coordinator.alchemyLab.noteAlchemy(.poisoned(
            weapon: coordinator.name(of: weapon),
            poison: poisonName,
            doses: doses
        ))
    }

    /// Mod Poison Dose Count, with the poison bound as the item.
    private func poisonDoses(of poison: FormID) -> Int32 {
        let subject = coordinator.runtime?.inventory.baselines.items.conditionSubject(of: poison)
        let value = coordinator.world.perkModified(
            1,
            at: .modPoisonDoseCount,
            on: .player,
            subjects: PerkEvaluationSubjects(owner: .player).binding(.item, to: subject),
            seams: ConditionContext()
        )
        return value.isFinite ? Int32(clamping: Int(max(1, value.rounded(.down)))) : 1
    }
}
