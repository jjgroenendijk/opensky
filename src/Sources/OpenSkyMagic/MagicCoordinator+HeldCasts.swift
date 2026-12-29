// Which effects a concentration spell holds, and whether its cast still runs.
// See docs/skyrim/magic/held-spells.md.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension MagicCoordinator.HeldCasts {
    /// The held cast that `payload` belongs to, or nil for another casting type.
    func cast(of payload: SpellPayload) -> HeldCast? {
        guard payload.isConcentration else { return nil }
        return held(
            payload.spell, by: payload.hasNoCaster ? nil : payload.caster,
            hand: payload.hand, delivery: payload.delivery
        )
    }

    /// The held cast of a spell that reaches its own caster.
    func cast(ofSpell spell: ReferenceKey, by caster: ReferenceKey) -> HeldCast? {
        guard
            let runtime = coordinator.caster, let data = runtime.castable(spell)?.data,
            data.castingType == .concentration
        else { return nil }
        return held(spell, by: caster, hand: runtime.castingHand, delivery: data.delivery)
    }

    /// Whether the cast that holds `effect` still runs, and near enough to `holder`.
    func goesOn(_ effect: ActiveEffect, on holder: ActorValueHolder) -> Bool {
        guard let caster = effect.caster, isHolding(effect.source.record, by: caster) else {
            return false
        }
        guard case let .castInReach(reach) = effect.held?.end else { return true }
        let feet = Dictionary(
            coordinator.world.spellHitCandidates().map { ($0.key, $0.feet) }
        ) { first, _ in first }
        guard let from = feet[caster], let to = feet[holder.key] else { return false }
        return simd_distance(from, to) <= reach
    }

    /// A spell that nobody holds, as a hazard casts it, leaves effects with their own time.
    private func held(
        _ spell: ReferenceKey, by caster: ReferenceKey?, hand: SpellHand?,
        delivery: MagicEffectDelivery
    ) -> HeldCast {
        let isHeld = caster.map { isHolding(spell, by: $0) } ?? false
        let bound: HeldCast.Bound = switch delivery {
        case .selfTarget where isHeld: .castInArea
        case .targetLocation where isHeld: .castInReach
        default: .time
        }
        return HeldCast(
            hand: hand, bound: bound,
            dualFactor: coordinator.caster?.costSettings.dualCastEffectiveness ?? 1
        )
    }

    private func isHolding(_ spell: ReferenceKey, by caster: ReferenceKey) -> Bool {
        let inHand = coordinator.caster?.casts.contains { slot, state in
            slot.caster == caster && state.spell == spell && state.phase == .concentrating
        }
        return inHand == true || coordinator.scriptedRuns[caster]?.spell.key == spell
    }
}
