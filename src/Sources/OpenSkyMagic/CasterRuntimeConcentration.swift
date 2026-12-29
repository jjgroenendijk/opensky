// Maintained casts: drain magicka while a concentration spell is held, renew its effects,
// and stop when magicka runs out or the release is due
// (<https://en.uesp.net/wiki/Skyrim:Magic_Overview>). See docs/skyrim/magic/held-spells.md.

import Foundation
import OpenSkyActorsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface

extension CasterRuntime {
    /// The spell-fire event reached a concentration hand waiting in `.ready`: the cost
    /// is checked here, and a cast that cannot pay resets the hand.
    @discardableResult
    public func fire(_ hand: SpellHand, on caster: ActorValueHolder) -> SpellCastOutcome {
        let hand = leadHand(of: hand, on: caster.key)
        let state = state(of: hand, on: caster.key)
        guard
            state.phase == .ready, let key = state.spell, let spell = castable(key),
            spell.data?.castingType == .concentration
        else { return .ignored }
        let cost = castCost(of: spell, dual: state.isDualCast, caster: caster)
        let available = pool(for: spell, caster: caster)
        guard cost <= available else {
            casts[slot(hand, caster)] = SpellCastState()
            endDualPartner(of: hand, lead: state, caster: caster)
            return record(hand, on: caster, .failed(
                spell.isStaff
                    ? .staffOutOfCharge(cost: cost, available: available)
                    : .insufficientMagicka(cost: cost, available: available)
            ))
        }
        return record(hand, on: caster, startConcentration(hand, spell: spell, caster: caster))
    }

    /// A concentration hand in `.ready` whose graph raised no spell-fire event fires
    /// after the same wait a fire-and-forget release gets.
    func awaitSpellFire(
        _ hand: SpellHand, spell: ResolvedSpell, delta: Float, caster: ActorValueHolder
    ) {
        guard spell.data?.castingType == .concentration else { return }
        var state = state(of: hand, on: caster.key)
        state.addFireWait(delta)
        casts[slot(hand, caster)] = state
        guard state.fireWait >= SpellReleaseLatch.fireWithoutGraphAfter else { return }
        fire(hand, on: caster)
    }

    /// Enters the held state: the drain starts and the first application lands now, so a
    /// maintained heal heals when it starts costing.
    func startConcentration(
        _ hand: SpellHand, spell: ResolvedSpell, caster: ActorValueHolder
    ) -> SpellCastOutcome {
        var state = state(of: hand, on: caster.key)
        state.beginConcentration()
        casts[slot(hand, caster)] = state
        castingHand = hand
        world?.spellWasCast(spell.key, by: caster.key)
        castingHand = nil
        applyOnce(hand, spell: spell, caster: caster)
        return .concentrating(
            spell: spell.key,
            costPerSecond: castCost(of: spell, dual: state.isDualCast, caster: caster)
        )
    }

    /// How long a held spell waits before it reaches its targets again, when its projectile
    /// gives no relaunch interval.
    static let renewalSeconds: Float = 0.25

    /// One frame of a maintained cast: drain, renew at most once, and stop when the magicka
    /// runs out, the cast duration is over, or the release is due.
    func maintain(
        _ hand: SpellHand,
        spell: ResolvedSpell,
        delta: Float,
        caster: ActorValueHolder
    ) -> SpellCastOutcome {
        var running = state(of: hand, on: caster.key)
        let perSecond = castCost(of: spell, dual: running.isDualCast, caster: caster)
        let available = pool(for: spell, caster: caster)
        let drain = perSecond * delta
        guard drain <= available else {
            // Take what is left rather than nothing: the caster paid for the
            // fraction of a second they got before the pool ran dry.
            pay(available, for: spell, caster: caster)
            casts[slot(hand, caster)] = SpellCastState()
            endDualPartner(of: hand, lead: running, caster: caster)
            return .failed(
                spell.isStaff
                    ? .staffOutOfCharge(cost: drain, available: available)
                    : .insufficientMagicka(cost: drain, available: available)
            )
        }
        pay(drain, for: spell, caster: caster)
        noteSkillUse(of: spell, amount: drain, caster: caster)
        running.spend(drain)
        running.addHeld(delta)
        casts[slot(hand, caster)] = running
        let castDuration = max(0, spell.data?.castDuration ?? 0)
        guard castDuration > 0 ? running.held < castDuration : !running.isReleasing else {
            return stopConcentration(hand, spell: spell.key, caster: caster)
        }
        if running.isRenewalDue {
            applyOnce(hand, spell: spell, caster: caster)
        }
        return .concentrating(spell: spell.key, costPerSecond: perSecond)
    }

    /// One application of a maintained spell's effect list.
    func applyOnce(
        _ hand: SpellHand,
        spell: ResolvedSpell,
        caster: ActorValueHolder
    ) {
        var state = state(of: hand, on: caster.key)
        state.noteApplied(interval: renewalInterval(of: spell, caster: caster))
        casts[slot(hand, caster)] = state
        castingHand = hand
        defer { castingHand = nil }
        _ = apply(spell, caster: caster, dual: state.isDualCast)
        tally.noteConcentrationHit()
    }

    /// An aimed spell uses its projectile's own relaunch interval when it has one.
    private func renewalInterval(of spell: ResolvedSpell, caster: ActorValueHolder) -> Float {
        guard spell.data?.delivery == .aimed else { return Self.renewalSeconds }
        return world?.relaunchInterval(of: spell.payload(caster: caster.key))
            ?? Self.renewalSeconds
    }

    public func stopConcentration(
        _ hand: SpellHand,
        spell: ReferenceKey,
        caster: ActorValueHolder
    ) -> SpellCastOutcome {
        let state = state(of: hand, on: caster.key)
        casts[slot(hand, caster)] = SpellCastState()
        endDualPartner(of: hand, lead: state, caster: caster)
        tally.noteCast()
        return .released(
            spell: spell,
            heldSeconds: state.held,
            magickaSpent: state.magickaSpent
        )
    }
}
