// The recoil of an NPC whose blow bounced off a block.
// See docs/skyrim/scripting/condition-functions-states.md.

import OpenSkyCombatInterface
import OpenSkyFormatsESM

/// What ends an NPC's recoil: the graph's `recoilStop`, or, for a graph without the event,
/// the end of the stagger phase.
nonisolated enum RecoilEnd: Equatable {
    case graphEvent
    case staggerPhase
}

extension CombatLoopRuntime {
    /// True while `key` recoils.
    func isRecoiling(_ key: ReferenceKey) -> Bool {
        switch recoilers[key] {
        case .graphEvent: true
        case .staggerPhase: behaviors[key]?.phase == .staggered
        case nil: false
        }
    }

    /// The attacker's blow bounced: its graph plays the recoil, and its swing ends.
    func startRecoil(of key: ReferenceKey, world: any CombatLoopWorld) {
        let takesEvent = world.raiseCombatEvent(CombatGraphNames.recoilStart, on: key)
        FightSteps(owner: self).noteStagger(of: key, playsClip: !takesEvent)
        recoilers[key] = takesEvent ? .graphEvent : .staggerPhase
    }

    /// A graph that refused `recoilStart` plays no recoil and sends no `recoilStop`.
    func dropRefusedRecoils(world: any CombatLoopWorld) {
        recoilers = recoilers.filter { key, end in
            end != .graphEvent
                || world.combatGraphTook(CombatGraphNames.recoilStart, on: key) != false
        }
    }

    /// A stagger replaces a recoil that still plays.
    func hearRecoil(_ event: String, from actor: ReferenceKey) {
        switch event {
        case CombatGraphNames.recoilStop, CombatGraphNames.staggerStart:
            recoilers.removeValue(forKey: actor)
        default:
            break
        }
    }
}
