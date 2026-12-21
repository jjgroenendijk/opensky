// The held-back death of both actors of a kill move. A death asked for while held is only
// noted; `KillActor`, `KillMoveEnd`, or the 15 s timer ends the hold. See
// docs/skyrim/animation/paired-animations.md#the-player-as-the-victim.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

extension IdleCoordinator {
    func startKillMoveHolds(_ play: PairedAnimationPlay) {
        guard play.isKillMove else { return }
        killMoveHolds[play.lead] = KillMoveHold(partner: play.partner)
        killMoveHolds[play.partner] = KillMoveHold(partner: play.lead)
    }

    /// True when `actor`'s death is held; the death attempt is noted.
    public func holdsDeath(of actor: ReferenceKey) -> Bool {
        guard killMoveHolds[actor] != nil else { return false }
        killMoveHolds[actor]?.deathTried = true
        return true
    }

    /// `KillActor` or `KillMoveEnd` from `actor`'s graph or clip.
    public func endKillMoveHold(of actor: ReferenceKey, on event: String) -> KillMoveHoldEnd {
        let ends = [KillMoveHoldRules.killEvent, KillMoveHoldRules.endEvent]
            .contains { event.caseInsensitiveCompare($0) == .orderedSame }
        guard ends, let hold = killMoveHolds.removeValue(forKey: actor) else { return .notHeld }
        return KillMoveHoldRules.end(hold, on: event)
    }

    /// The 15 s timer counts only while the actor is not flying.
    func advanceKillMoveHolds(by seconds: Float, actors: [ReferenceKey: IdleActorPresence]) {
        guard seconds > 0 else { return }
        for actor in killMoveHolds.keys.sorted() where actors[actor]?.isFlying != true {
            killMoveHolds[actor]?.remaining -= seconds
            guard let hold = killMoveHolds[actor], hold.remaining <= 0 else { continue }
            killMoveHolds[actor] = nil
            if
                case let .dies(killer) = KillMoveHoldRules
                    .end(hold, on: KillMoveHoldRules.endEvent)
            {
                world?.killHeldActor(actor, killer: killer)
            }
        }
    }
}
