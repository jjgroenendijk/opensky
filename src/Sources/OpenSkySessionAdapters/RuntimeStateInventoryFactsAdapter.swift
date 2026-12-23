import Foundation
import OpenSkyActorPresentation
public import OpenSkyActorsInterface
import OpenSkyAIPackages
public import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWeather
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `RuntimeStateInventoryFactsAdapter` reads from the session.
@MainActor
public protocol RuntimeStateInventoryFactsHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var inventory: any InventoryPort { get }
    var menuWorld: any MenuWorldPort { get }
    var ragdoll: any RagdollPort { get }
    var vehicleWorld: any VehicleWorldPort { get }
}

/// Part of `RuntimeStateWorldAdapter`, over its own narrow host.
public struct RuntimeStateInventoryFactsAdapter {
    public let game: any RuntimeStateInventoryFactsHost
    public let state: RuntimeStatePartState

    /// The player's traits a condition reads: sex, race, and gait.
    public var playerTraits: PlayerTraits {
        PlayerTraits(game: game)
    }
}

extension RuntimeStateInventoryFactsAdapter {
    /// The player's item counts; any other holder, and every actor's equipment, is read
    /// on demand when a condition asks.
    public func inventoryResolution(context: ConditionContext) -> InventoryConditionResolution? {
        guard let runtime = game.inventory.runtime else { return nil }
        let key = InventoryViewKey(
            runtime: ObjectIdentifier(runtime),
            writes: runtime.inventory.store.revision(of: [.inventory]),
            hasEquipment: game.inventory.equipment != nil
        )
        let items = state.conditionCaches.inventory.value(for: key) {
            freshInventoryResolution(runtime: runtime)
        }
        let inventory = game.inventory
        let magic = context.magic
        return items.readingEquipment { [weak inventory] actor in
            guard var facts = inventory?.itemConditions.conditionEquipment(of: actor) else {
                return nil
            }
            let spells = magic.state(of: actor)?.handSpells ?? [:]
            facts.rightHandType = Self.handType(facts.rightWeapon, spell: spells[.right] != nil)
            facts.leftHandType = Self.leftHandType(facts, spell: spells[.left] != nil)
            return facts
        }
    }

    private func freshInventoryResolution(
        runtime: any WorldItemRuntimePort
    ) -> InventoryConditionResolution {
        let stacks = runtime.inventory.inventory(of: runtime.player).stacks
        let equipped = game.inventory.equipment?.equipped(on: runtime.player) ?? []
        return InventoryConditionResolution(
            counts: [.player: stacks.reduce(into: [:]) { $0[$1.item, default: 0] += $1.count }],
            equipped: [.player: Set(equipped)],
            keywordCounts: [
                .player: game.inventory.itemConditions
                    .conditionKeywordCounts(of: .player) ?? [:]
            ],
            lookup: inventoryLookup()
        )
    }

    /// Conditions run on the main actor, as the whole simulation does.
    private func inventoryLookup() -> InventoryConditionLookup {
        let inventory = game.inventory
        return InventoryConditionLookup(
            count: { [weak inventory] item, holder in
                MainActor
                    .assumeIsolated { inventory?.scriptItems.scriptItemCount(item, in: holder) }
            },
            isEquipped: { [weak inventory] item, holder in
                MainActor
                    .assumeIsolated { inventory?.scriptItems.scriptIsEquipped(item, on: holder) }
            },
            keywordCounts: { [weak inventory] holder in
                MainActor
                    .assumeIsolated { inventory?.itemConditions.conditionKeywordCounts(of: holder) }
            }
        )
    }

    /// A weapon wins, then a shield or other armour, then a torch, then a spell.
    nonisolated static func leftHandType(_ facts: ActorEquipmentFacts, spell: Bool) -> Int32 {
        if facts.leftWeapon == nil {
            if facts.hasShield {
                return CombatHandType.shield.rawValue
            }
            if facts.hasTorch {
                return CombatHandType.torch.rawValue
            }
        }
        return handType(facts.leftWeapon, spell: spell)
    }

    nonisolated private static func handType(_ weapon: EquippedWeaponFacts?, spell: Bool) -> Int32 {
        if let weapon {
            return CombatHandType(weapon: weapon.animationType).rawValue
        }
        return spell ? CombatHandType.spell.rawValue : CombatHandType.handToHand.rawValue
    }

    /// Nil without an inventory or actor values, which `IsOverEncumbered` reports.
    public func playerIsOverEncumbered() -> Bool? {
        guard
            game.inventory.runtime != nil,
            let values = game.actorValues.runtime,
            let capacity = values.value(at: ActorValueIdentity.carryWeightIndex, on: .player)
        else { return nil }
        guard
            !values.godMode, game.vehicleWorld.vehicles.core.mounts[.player] == nil
        else { return false }
        return FastTravelRule.isOverencumbered(
            carried: game.inventory.armourWeights.playerCarriedWeight, capacity: capacity
        )
    }
}

extension RuntimeStateInventoryFactsAdapter {
    /// The player's traits a condition reads, apart from the item facts.
    public struct PlayerTraits {
        let game: any RuntimeStateInventoryFactsHost

        /// The player's sex and race from the race menu, and the gait the walk uses.
        public func fill(_ state: inout ActorConditionState) {
            if let identity = game.menuWorld.playerIdentity {
                state.isFemale = identity.isFemale
                state.race = identity.race
            }
            let gait = game.gameSession?.locomotion.status.gait
            state.isSneaking = gait.map { $0 == .sneak }
            state.isSprinting = gait.map { $0 == .sprint }
            state.isSwimming = gait.map { $0 == .swim }
        }
    }
}
