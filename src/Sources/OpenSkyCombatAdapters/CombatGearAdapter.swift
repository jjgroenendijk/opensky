import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyAudio
import OpenSkyBehavior
import OpenSkyCells
public import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
import OpenSkyNavigation
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `CombatGearAdapter` reads from the session.
@MainActor
public protocol CombatGearHost: AnyObject, SendableMetatype {
    var inventory: any InventoryPort { get }
    var magic: any MagicPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `CombatWorldAdapter`, over its own narrow host.
public struct CombatGearAdapter {
    public let game: any CombatGearHost
}

extension CombatGearAdapter {
    public var equipment: (any EquipmentAccess)? {
        game.inventory.equipment
    }

    public func magicInfluence(of key: ReferenceKey) -> ActorMagicInfluence {
        game.magic.archetypeActions.influence(of: key)
    }

    public func breakConcealment(of key: ReferenceKey) {
        game.magic.archetypeActions.breakConcealment(of: key)
    }

    public func enchantmentProfile(of item: FormID) -> ItemEnchantmentProfile? {
        game.magic.weaponEnchantments.enchantmentProfile(of: item, on: .player)
    }

    public func temperLevel(of item: FormID) -> Int32 {
        guard let runtime = game.inventory.runtime else { return 0 }
        return runtime.inventory.temperLevel(of: item, in: runtime.player)
    }

    public func equippedItems(of key: ReferenceKey) -> [(item: FormID, temperLevel: Int32)] {
        guard
            let runtime = game.inventory.runtime,
            game.inventory.equipment != nil,
            let holder = key == .player ? runtime.player : game.streamer.residents
                .inventoryHolder(of: key)
        else { return [] }
        return runtime.inventory.wornItems(of: holder)
    }

    public func leftHand(of key: ReferenceKey) -> LeftHandHold? {
        guard
            let runtime = game.inventory.runtime,
            let holder = key == .player ? runtime.player : game.streamer.residents
                .inventoryHolder(of: key)
        else { return nil }
        return game.inventory.equipment?.leftHand(on: holder)
    }

    public func hasReadiedSpell(in hand: SpellHand) -> Bool {
        game.magic.itemUse.hasReadiedSpell(in: hand)
    }

    public func playerCarriedItems() -> [FormID] {
        guard let runtime = game.inventory.runtime else { return [] }
        return runtime.inventory.inventory(of: runtime.player).stacks.map(\.item)
    }

    public func carriedItems(of key: ReferenceKey) -> [FormID] {
        guard
            let runtime = game.inventory.runtime,
            let holder = key == .player ? runtime.player : game.streamer.residents
                .inventoryHolder(of: key)
        else { return [] }
        return runtime.inventory.inventory(of: holder).stacks.map(\.item)
    }

    @discardableResult
    public func addItem(_ item: FormID, count: Int32, to key: ReferenceKey) -> Bool {
        guard
            let runtime = game.inventory.runtime,
            let holder = game.streamer.residents.inventoryHolder(of: key)
        else { return false }
        return attempt { try runtime.inventory.add(item, count: count, to: holder) } != nil
    }

    public func itemCount(_ item: FormID, of key: ReferenceKey) -> Int {
        guard
            let runtime = game.inventory.runtime,
            let holder = game.streamer.residents.inventoryHolder(of: key)
        else { return 0 }
        return Int(runtime.inventory.inventory(of: holder).count(of: item))
    }

    public func weaponRule(of key: ReferenceKey) -> RaceWeaponRule {
        guard
            let inventory = game.inventory.runtime?.inventory,
            let holder = game.streamer.residents.inventoryHolder(of: key),
            case let .actor(base) = holder.owner
        else { return .any }
        return inventory.baselines
            .weaponChoice(ofActor: base, roll: inventory.roll(of: holder)).rule
    }

    public func hold(_ set: CombatHeldSet, on key: ReferenceKey) -> Bool {
        guard
            let equipment = game.inventory.equipment,
            let holder = game.streamer.residents.inventoryHolder(of: key),
            attempt({
                try CombatHandChange(
                    equipment: equipment, holder: holder, spells: spellHands(of: holder)
                ).hold(set)
            }) != nil
        else { return false }
        game.magic.weaponEnchantments.equipmentChanged(on: holder)
        return true
    }

    private func spellHands(of holder: InventoryHolder) -> CombatSpellHands? {
        guard let caster = game.magic.caster, case let .actor(base) = holder.owner
        else { return nil }
        return CombatSpellHands(
            book: caster.spellbook,
            holder: ActorValueHolder(
                key: holder.key,
                subject: .actor(base: base),
                cell: holder.cell
            )
        )
    }

    @discardableResult
    public func removeOne(_ item: FormID, from key: ReferenceKey) -> Bool {
        guard
            let runtime = game.inventory.runtime,
            let holder = key == .player ? runtime.player : game.streamer.residents
                .inventoryHolder(of: key)
        else { return false }
        return attempt { try runtime.inventory.remove(item, count: 1, from: holder) } != nil
    }

    @discardableResult
    public func removeOneFromPlayer(_ item: FormID) -> Bool {
        guard let runtime = game.inventory.runtime else { return false }
        return attempt { try runtime.inventory.remove(item, count: 1, from: runtime.player) } != nil
    }
}

extension CombatGearAdapter: CombatGearReads {}
