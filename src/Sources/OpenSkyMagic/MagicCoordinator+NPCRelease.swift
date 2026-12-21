// An NPC's fire-and-forget release waits for its hand's spell-fire annotation, as the
// player's does, so the spell leaves when the clip throws it.
// See docs/skyrim/animation/animation-events.md#release-events.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMagicInterface

extension MagicCoordinator {
    /// Lets the NPC's graph throw the spell in `hand`; it leaves on the spell-fire event, with
    /// no time-out. A hand that is not ready, holds a concentration spell, or has no running
    /// graph to throw it releases at once.
    @discardableResult
    public func releaseNPCSpell(
        _ hand: SpellHand, by key: ReferenceKey, hasGraph: Bool
    ) -> Bool {
        guard
            key != .player,
            let caster,
            let holder = world.actorValueHolder(for: key)
        else { return false }
        let state = caster.state(of: hand, on: key)
        let concentration = state.spell
            .flatMap { caster.spellbook.record($0)?.data?.castingType } == .concentration
        guard state.phase == .ready, !concentration, hasGraph else {
            return Self.releaseNow(hand, caster: caster, holder: holder)
        }
        castingState.npcReleases.insert(CastSlot(caster: key, hand: hand))
        return true
    }

    /// Notes a spell-fire event from an NPC's graph for the hands it releases.
    func hearNPCSpellFire(_ event: String, from actor: ReferenceKey) {
        for hand in SpellHand.allCases {
            let slot = CastSlot(caster: actor, hand: hand)
            guard castingState.npcReleases.contains(slot) else { continue }
            let names = [SpellFireGraphNames.event(of: hand), SpellFireGraphNames.staff]
                + (caster?.state(of: hand, on: actor).isDualCast == true
                    ? [SpellFireGraphNames.event(of: hand.other)] : [])
            if names.contains(where: { $0.caseInsensitiveCompare(event) == .orderedSame }) {
                castingState.npcFired.insert(slot)
            }
        }
    }

    /// One frame of the NPC releases that wait: a heard event fires them.
    func advanceNPCReleases() {
        guard let caster else { return }
        let slots = castingState.npcReleases.sorted {
            ($0.caster, $0.hand.rawValue) < ($1.caster, $1.hand.rawValue)
        }
        for slot in slots {
            let fired = castingState.npcFired.contains(slot)
            guard
                let holder = world.actorValueHolder(for: slot.caster),
                caster.phase(of: slot.hand, on: slot.caster) == .ready
            else {
                castingState.npcReleases.remove(slot)
                castingState.npcFired.remove(slot)
                continue
            }
            guard fired else { continue }
            castingState.npcReleases.remove(slot)
            castingState.npcFired.remove(slot)
            Self.releaseNow(slot.hand, caster: caster, holder: holder)
        }
    }

    func isNPCReleaseWaiting(_ slot: CastSlot) -> Bool {
        castingState.npcReleases.contains(slot)
    }

    /// A maintained cast under its minimum keeps running after release. An NPC has no
    /// button still held, so that cast is dropped instead.
    @discardableResult
    private static func releaseNow(
        _ hand: SpellHand, caster: CasterRuntime, holder: ActorValueHolder
    ) -> Bool {
        let outcome = caster.release(hand, on: holder)
        if caster.phase(of: hand, on: holder.key).isCasting {
            caster.cancel(hand, on: holder)
        }
        return outcome.isFinished
    }
}
