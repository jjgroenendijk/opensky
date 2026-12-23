// Which actors the social pass counts, and when each one looks around.
// docs/skyrim/dialogue/random-conversations.md#random-conversations-adia and
// docs/skyrim/dialogue/watching-and-bodies.md#the-detection-pass.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface

nonisolated extension SocialEventCore {
    /// Keeps the list of loaded actors, rolls the timer of each new one, and notes who fights
    /// when an actor dies.
    static func noteResidents(
        _ frame: SocialFrame, settings: SocialSettings, state: inout SocialState
    ) {
        let loaded = Set(frame.actors.map(\.key))
        for key in state.order where !loaded.contains(key) {
            leave(key, state: &state)
        }
        let known = Set(state.order)
        for actor in frame.actors where actor.key != .player && !known.contains(actor.key) {
            state.order.append(actor.key)
            if state.socialTimers[actor.key] == nil {
                state.socialTimers[actor.key] = rollTimer(settings, &state.random)
            }
        }
        let fighters = Set(frame.actors.filter(\.isInCombat).map(\.key))
        for body in frame.actors where body.isDead && state.living.contains(body.key) {
            state.bodyIgnorers[body.key] = fighters.union(state.fighters)
        }
        state.living = Set(frame.actors.filter { !$0.isDead }.map(\.key))
        state.fighters = fighters
        state.changingSeats = Set(frame.actors.filter(\.isChangingSeat).map(\.key))
    }

    /// The last actor of the list takes the place of one that leaves.
    private static func leave(_ key: ReferenceKey, state: inout SocialState) {
        guard let index = state.order.firstIndex(of: key) else { return }
        state.order.swapAt(index, state.order.count - 1)
        state.order.removeLast()
        state.socialTimers[key] = nil
        state.nextReactions[key] = nil
        state.askers.remove(key)
    }

    /// The actors whose own detection pass is due. Each one gets a new random time.
    static func takeReactors(
        _ frame: SocialFrame, state: inout SocialState
    ) -> Set<ReferenceKey> {
        var due: Set<ReferenceKey> = []
        let span = SocialLimits.reactionSeconds
        for actor in frame.actors
            where actor.mayLook && frame.now >= state.nextReactions[actor.key] ?? -.infinity
        {
            due.insert(actor.key)
            let unit = Double(state.random.next() % 1000) / 1000
            state.nextReactions[actor.key] = frame.now + span.lowerBound
                + (span.upperBound - span.lowerBound) * unit
        }
        return due
    }
}
