// Worn armour at its Mod Armor Weight value: Conditioning and Unhindered make worn
// armour weigh nothing. The carried total and the detection noise both read it.
// See docs/skyrim/progression/perk-entry-points.md.

import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyProgressionInterface

/// One worn armour piece: its record weight and what the wearer's perks make of it.
nonisolated struct WornArmourWeight: Equatable, Sendable {
    let authored: Float
    let worn: Float
}

extension InventoryCoordinator.ArmourWeights {
    /// What the player carries, with worn armour at its perk weight.
    public var playerCarriedWeight: Float {
        guard let runtime = coordinator.runtime else { return 0 }
        let saved = wornArmourWeights().reduce(0) { $0 + $1.authored - $1.worn }
        return max(0, runtime.inventory.carriedWeight(of: runtime.player) - saved)
    }

    /// The weight of the armour the player wears, after perks. UESP counts armour
    /// only in movement noise; a carried sword makes none.
    public var playerWornArmourWeight: Float {
        wornArmourWeight(of: .player)
    }

    /// The weight of the armour `holder` wears, after its perks.
    public func wornArmourWeight(of holder: InventoryHolder) -> Float {
        wornArmourWeights(of: holder).reduce(0) { $0 + $1.worn }
    }

    func wornArmourWeights(of holder: InventoryHolder = .player) -> [WornArmourWeight] {
        guard let runtime = coordinator.runtime else { return [] }
        let items = runtime.inventory.baselines.items
        let owner = holder.key
        let player = holder == .player ? runtime.player : holder
        return runtime.inventory.inventory(of: player).equipped.compactMap { item in
            guard let definition = items.definition(item), definition.family == .armor else {
                return nil
            }
            let authored = max(0, definition.weight)
            let worn = coordinator.world.perkModified(
                authored,
                at: .modArmorWeight,
                on: owner,
                subjects: PerkEvaluationSubjects(owner: owner)
                    .binding(.item, to: items.conditionSubject(of: item)),
                seams: ConditionContext()
            )
            return WornArmourWeight(authored: authored, worn: max(0, worn))
        }
    }
}
