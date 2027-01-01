// An NPC's spell waits for its hand's spell-fire annotation, as the player's does, so it
// leaves when the clip throws it.
// See docs/skyrim/animation/animation-events.md#release-events.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMagicInterface

extension MagicCoordinator {
    /// Lets the NPC's graph throw the spell in `hand`; it leaves on the spell-fire event, with
    /// no time-out. A hand that is not ready or holds a concentration spell releases at once.
    @discardableResult
    public func releaseNPCSpell(_ hand: SpellHand, by key: ReferenceKey) -> Bool {
        guard
            key != .player,
            let caster,
            let holder = world.actorValueHolder(for: key)
        else { return false }
        let state = caster.state(of: hand, on: key)
        guard state.phase == .ready, !caster.isConcentration(state) else {
            return Self.releaseNow(hand, caster: caster, holder: holder)
        }
        castingState.npcReleases.insert(CastSlot(caster: key, hand: hand))
        return true
    }

    /// Notes a spell-fire event from an NPC's graph for the hands it releases, and for the
    /// concentration spells that start on it.
    func hearNPCSpellFire(_ event: String, from actor: ReferenceKey) {
        castingCues.hearCastEvents([event], from: actor)
        for hand in SpellHand.allCases {
            let slot = CastSlot(caster: actor, hand: hand)
            guard castingState.npcReleases.contains(slot) || awaitsStart(slot) else { continue }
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
        let slots = castingState.npcReleases.union(castingState.npcFired).sorted {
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
            if awaitsStart(slot) {
                caster.fire(slot.hand, on: holder)
            } else {
                Self.releaseNow(slot.hand, caster: caster, holder: holder)
            }
        }
    }

    /// The hand holds a charged concentration spell that has not started.
    private func awaitsStart(_ slot: CastSlot) -> Bool {
        guard let caster else { return false }
        let state = caster.state(of: slot.hand, on: slot.caster)
        return state.phase == .ready && caster.isConcentration(state)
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
