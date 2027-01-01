// The casting hands' behaviour graph events: each frame compares every hand with the
// last and raises the start, ready, and release events on the caster's graph. An NPC's
// graph also gets its `bWantCast` flags. See docs/skyrim/magic/casting-graph.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

extension MagicCoordinator.CastingCueTracker {
    /// Compares one hand with the last frame and raises what changed.
    func advanceGraphEvents(of slot: CastSlot, state: SpellCastState, cast: Bool) {
        let old = coordinator.castingState.graphHands[slot] ?? CastingGraphHand()
        let new = graphHand(of: state, slot: slot)
        let wants = { (hand: CastingGraphHand) in hand.phase.isCasting && !hand.isReleasing }
        if slot.caster != .player, wants(old) != wants(new) {
            coordinator.pendingCommands.append(.actorGraphFlag(
                CastingGraphNames.wantCast(slot.hand), value: wants(new),
                actor: slot.caster
            ))
        }
        if let start = CastingGraphEventRule.start(of: slot.hand, from: old, to: new) {
            raise(start, by: slot.caster)
        }
        // The start goes out first: the graph's next update must find the casting clips.
        for event in CastingGraphEventRule.events(slot.hand, from: old, to: new, cast: cast) {
            raise(event, by: slot.caster)
        }
        coordinator.castingState.graphHands[slot] = new.phase == .idle ? nil : new
    }

    private func raise(_ event: String, by caster: ReferenceKey) {
        coordinator.pendingCommands.append(
            caster == .player ? .playerGraphEvent(event) : .actorGraphEvent(event, actor: caster)
        )
        coordinator.castingState.lastGraphEvent = event
    }

    private func graphHand(of state: SpellCastState, slot: CastSlot) -> CastingGraphHand {
        var hand = CastingGraphHand(phase: state.phase, spell: state.spell)
        hand.awaitsBegin = state.awaitsBeginCast
        hand.isDualLead = state.dualRole == .lead
        hand.isDualPartner = state.dualRole == .partner
        hand.isReleasing = slot.caster == .player
            ? coordinator.castingState.releaseLatch.isWaiting(slot.hand)
            : coordinator.isNPCReleaseWaiting(slot)
        guard
            let spell = state.spell.flatMap({ coordinator.caster?.castable($0) }),
            let data = spell.data
        else { return hand }
        hand.isConcentration = data.castingType == .concentration
        var graphSpell = CastGraphSpell(castingType: data.castingType, delivery: data.delivery)
        if let store = coordinator.effects?.effects {
            // A ward spell's keyword may sit on a second effect, as Lesser Ward's does.
            let keywords = spell.effects.compactMap(\.effect)
                .reduce(into: Set<ReferenceKey>()) { $0.formUnion(store.keywordKeys(of: $1)) }
            let named = { (name: String) in
                coordinator.world.keyword(editorID: name).map(keywords.contains) == true
            }
            graphSpell.isWard = named("MagicWard")
            graphSpell.isTelekinesis = named("MagicTelekinesis")
            graphSpell.isRitual = CastGraphSpell.ritualKeywords.contains(where: named)
        }
        hand.start = graphSpell.startEvent
        hand.isRitual = graphSpell.isRitual
        return hand
    }
}
