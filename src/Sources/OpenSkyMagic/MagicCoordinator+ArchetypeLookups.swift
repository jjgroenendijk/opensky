// The questions the active-effect runtime asks the world, set up once at load: what kind of
// source an effect came from, and which actors are undead.

public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyProgressionInterface

extension MagicCoordinator.ArchetypeLookups {
    /// Gives the runtime the lookups it cannot make itself.
    func prepareArchetypeLookups() {
        coordinator.withEffects { runtime in
            runtime.holderResolver = { [weak coordinator] key in
                coordinator?.world.actorValueHolder(for: key)
            }
            runtime.healthLossFactor = { [weak coordinator] holder in
                coordinator?.world.healthLossFactor(of: holder.key) ?? 1
            }
            runtime.isUndead = { [weak coordinator] holder in
                coordinator?.world.actorHasKeyword(Self.undeadKeyword, on: holder) ?? false
            }
            runtime.sourceCategory = { [weak coordinator] source in
                coordinator?.archetypeLookups.category(of: source) ?? .other
            }
            runtime.entryConditions = { [weak coordinator] effect in
                coordinator?.carriedSpells.entryConditions(of: effect)
            }
            runtime.castGoesOn = { [weak coordinator] effect, holder in
                coordinator?.heldCasts.goesOn(effect, on: holder) ?? false
            }
            runtime.worldRefusal = { [weak coordinator] archetype, holder in
                coordinator?.weaponArchetypes.worldRefusal(archetype, on: holder)
            }
            runtime.playerSlowShare = { [weak coordinator] source in
                coordinator?.slowTimeClock.playerShare(under: source) ?? 1
            }
            runtime.valueAndParts = coordinator.holdSettings.valueAndParts
            runtime.world = coordinator.rules.world
        }
    }

    /// What kind of record `source` is, for the cures.
    func category(of source: ActiveEffectSource) -> ActiveEffectSourceCategory {
        switch source.kind {
        case .spell, .ability:
            switch coordinator.caster?.spellbook.record(source.record)?.spellType {
            case .disease: .disease
            case .addiction: .addiction
            default: .other
            }
        case .potion:
            isPoison(source.record) ? .poison : .other
        case .ingredient, .enchantment, .perk, .equipAbility:
            .other
        }
    }

    /// Whether `record` is an `ALCH` with the Poison flag.
    func isPoison(_ record: ReferenceKey) -> Bool {
        guard
            case let .plugin(plugin, objectID) = record,
            let items = coordinator.world.inventory?.baselines.items,
            let id = coordinator.effects?.effects.loadOrderFormID(
                ResolvedFormID(plugin: plugin, objectID: objectID)
            )
        else { return false }
        return items.ingestibles[id.rawValue]?.flags.contains(.poison) == true
    }

    /// The keyword Turn Undead requires on its target.
    static let undeadKeyword = "ActorTypeUndead"
}

extension MagicCoordinator {
    /// Whether `key` carries an effect that `spell` applied, as a placed hazard asks before
    /// it casts again.
    public func actor(_ key: ReferenceKey, hasSpell spell: ReferenceKey) -> Bool {
        EffectLookups(owner: self).actor(key, hasSpell: spell)
    }
}

extension MagicCoordinator {
    /// Reads of the effects running on an actor.
    struct EffectLookups {
        let owner: MagicCoordinator
    }
}

extension MagicCoordinator.EffectLookups {
    /// Whether `key` carries an effect that `spell` applied, as a placed hazard asks before
    /// it casts again.
    func actor(_ key: ReferenceKey, hasSpell spell: ReferenceKey) -> Bool {
        guard
            let effects = owner.effects,
            let holder = owner.world.actorValueHolder(for: key) else { return false }
        return effects.active(on: holder).contains { $0.source.record == spell }
    }
}
