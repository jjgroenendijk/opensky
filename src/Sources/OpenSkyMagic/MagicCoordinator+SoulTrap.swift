// The session side of soul trap: a death under the effect, or `Actor.TrapSoul`, fills
// the smallest empty gem the caster carries. See docs/skyrim/magic/soul-trap.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import OpenSkyWorldState

extension MagicCoordinator.SoulTrapping {
    /// Called once for each death. Soul Siphon feeds `weapon`, which dealt the blow, then the soul
    /// is trapped when a soul trap effect is on the dying actor.
    @discardableResult
    public func noteDeath(
        of victim: ReferenceKey,
        killer: ReferenceKey? = nil,
        weapon: FormID? = nil
    ) -> SoulTrapOutcome? {
        dispelTraps(castBy: victim)
        guard
            let effects = coordinator.effects,
            let holder = coordinator.world.actorValueHolder(for: victim)
        else { return nil }
        if let killer, let weapon {
            siphonSoul(of: holder, killer: killer, weapon: weapon)
        }
        let casters = effects.active(on: holder)
            .filter { effects.rule(of: $0) == .world(.soulTrap) }
            .compactMap(\.caster)
        let caster = casters.contains(.player) ? .player : casters.first
        let outcome = caster.map { trapSoul(of: victim, by: $0) }
        coordinator.withEffects { $0.dispelOnDeath(of: holder) }
        return outcome
    }

    /// A soul trap ends when its caster dies, and fills no gem.
    private func dispelTraps(castBy caster: ReferenceKey) {
        let holders = ([.player] + coordinator.world.residentActorKeys())
            .compactMap { coordinator.world.actorValueHolder(for: $0) }
        coordinator.withEffects { effects in
            for holder in holders {
                let traps = Set(effects.active(on: holder).filter {
                    $0.caster == caster && effects.rule(of: $0) == .world(.soulTrap)
                }.map(\.sequence))
                guard !traps.isEmpty else { continue }
                effects.dispel(on: holder) { traps.contains($0.sequence) }
            }
        }
    }

    /// `Actor.TrapSoul`: fills a gem the caster carries with `victim`'s soul.
    @discardableResult
    public func trapSoul(of victim: ReferenceKey, by caster: ReferenceKey) -> SoulTrapOutcome {
        guard
            !coordinator.takenSouls.contains(victim),
            let inventory = coordinator.world.inventory,
            let effects = coordinator.effects,
            let holder = coordinator.world.actorValueHolder(for: victim),
            let carrier = coordinator.world.actorValueHolder(for: caster)
                .map(InventoryHolder.init(actor:))
        else { return .notFilled }
        let soul = SoulTrap.soul(
            level: effects.values.baseline(of: holder).level,
            isNPC: coordinator.world.actorHasKeyword("ActorTypeNPC", on: holder),
            settings: coordinator.rules.soulTrap
        )
        guard let chosen = SoulTrap.gem(for: soul, among: carriedGems(inventory, of: carrier))
        else {
            if caster == .player {
                coordinator.world.postNotification(coordinator.texts.magic.word(
                    "sSoulGemTooSmall",
                    or: "No soul gem large enough"
                ))
            }
            return .noGem(soul)
        }
        fill(chosen, with: soul, in: inventory, of: carrier)
        coordinator.takenSouls.insert(victim)
        guard caster == .player else { return .trapped(soul, gem: chosen.item) }
        coordinator.incrementStat("Souls Trapped")
        coordinator.world.postNotification(coordinator.texts.magic.word(
            "sSoulCaptured",
            or: "Soul captured!"
        ))
        return .trapped(soul, gem: chosen.item)
    }

    /// `holder`'s soul gems, one candidate per held copy.
    func carriedGems(
        _ inventory: any InventoryAccess, of holder: InventoryHolder = .player
    ) -> [SoulGemCandidate] {
        let gems = inventory.baselines.items.soulGems
        return Set(inventory.inventory(of: holder).stacks.map(\.item))
            .sorted { $0.rawValue < $1.rawValue }
            .flatMap { item -> [SoulGemCandidate] in
                guard let gem = gems[item.rawValue] else { return [] }
                return inventory.copies(of: item, in: holder).map {
                    SoulGemCandidate(item: item, gem: gem, copy: $0)
                }
            }
    }

    /// A gem whose record links a filled one (vanilla: grand and black) becomes that
    /// record, as the game's filled gems stack; any other gem copy keeps the soul itself.
    private func fill(
        _ gem: SoulGemCandidate,
        with soul: TrappedSoul,
        in inventory: any InventoryAccess,
        of holder: InventoryHolder
    ) {
        if
            let linked = gem.gem.linkedGem,
            Int(soul.size.rawValue) >= gem.capacity,
            attempt({ try inventory.remove(gem.item, count: 1, from: holder) }) != nil
        {
            _ = attempt { try inventory.add(linked, count: 1, to: holder) }
            return
        }
        let size = soul.size.rawValue
        inventory.editCopy(of: gem.item, in: holder, where: { $0 == gem.copy }, { $0.soul = size })
    }
}

extension MagicCoordinator.SoulTrapping {
    /// Soul Siphon: entry point 78 gives the share of `victim`'s soul that goes into
    /// the weapon that dealt the blow, while the killer still holds it. The perk's own
    /// condition leaves people out.
    @discardableResult
    func siphonSoul(
        of victim: ActorValueHolder, killer: ReferenceKey, weapon item: FormID
    ) -> EnchantmentCharge? {
        guard
            let runtime = coordinator.effects,
            let items = coordinator.world.inventory?.baselines.items,
            let owner = coordinator.world.actorValueHolder(for: killer),
            let weapon = rechargeableWeapon(on: owner, staves: false, item: item)
        else { return nil }
        let share = coordinator.world.perkModified(
            0, at: .modSoulPctCapturedToWeapon, on: killer,
            subjects: PerkEvaluationSubjects(owner: killer, target: victim.key)
                .binding(.item, to: items.conditionSubject(of: weapon.profile.item)),
            seams: ConditionContext()
        )
        guard share > 0 else { return nil }
        let soul = SoulTrap.soul(
            level: runtime.values.baseline(of: victim).level,
            isNPC: coordinator.world.actorHasKeyword("ActorTypeNPC", on: victim),
            settings: coordinator.rules.soulTrap
        )
        return EnchantmentLedger(store: runtime.store, inventory: coordinator.world.inventory)
            .recharge(weapon.profile, by: SoulTrap.charge(of: soul.size) * share, on: owner)
    }
}

extension MagicCoordinator.SoulTrapping {
    /// The first equipped weapon with a metered charge below full, or only `item`.
    func rechargeableWeapon(
        on holder: ActorValueHolder, staves: Bool, item: FormID? = nil
    ) -> RechargeableWeapon? {
        guard
            let runtime = coordinator.effects,
            let equipment = coordinator.world.equipment else { return nil }
        let ledger = EnchantmentLedger(store: runtime.store, inventory: coordinator.world.inventory)
        return equipment.equipped(on: InventoryHolder(actor: holder)).lazy
            .filter { item == nil || $0 == item }
            .compactMap {
                coordinator.weaponEnchantments.enchantmentProfile(
                    of: $0,
                    on: InventoryHolder(actor: holder)
                )
            }
            .filter { !$0.isWorn && (staves || !$0.isStaff) }
            .map { RechargeableWeapon(profile: $0, charge: ledger.charge(of: $0, on: holder)) }
            .first { $0.charge.isMetered && $0.charge.remaining < $0.charge.capacity }
    }
}
