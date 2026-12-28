// An NPC archer's shot as its behaviour graph plays it: the release waits for the
// graph's full draw, and the arrow leaves on the graph's release mark.
// See docs/skyrim/combat/archery.md#npc-archers.

import OpenSkyCombatInterface
public import OpenSkyFormatsESM

/// One shot of an NPC whose graph took the draw event. An archer without a running
/// graph has none, and its shot follows the combat loop's timers alone.
nonisolated struct NPCGraphShot: Equatable, Sendable {
    /// True once the graph fired `bowDrawn`.
    var isDrawn = false
    /// The shot asked for by `attackRelease`, waiting for the graph's `arrowRelease`.
    var loosing: CombatArrowShot?
    private(set) var seconds: Float = 0

    /// How long a graph may hold one shot before the loop drops it, so a graph that
    /// never fires its marks cannot hold the archer's attacks forever. OpenSky's own.
    static let longestSeconds: Float = 2 * RangedFiringHold.maximumHold

    /// The shot a fixed step later, or nil once it is too old.
    func aged(by step: Float) -> Self? {
        var next = self
        next.seconds += step
        return next.seconds > Self.longestSeconds ? nil : next
    }

    /// What one event the graph fired does to the shot. Returns the shot that leaves now.
    mutating func hear(_ event: String) -> CombatArrowShot? {
        switch event {
        case ArcheryGraphNames.bowDrawn:
            isDrawn = true
        case ArcheryGraphNames.arrowRelease:
            defer { loosing = nil }
            return loosing
        default:
            break
        }
        return nil
    }
}

extension CombatLoopRuntime {
    /// Hands one event an NPC's graph fired to that actor's shot and stagger. An arrow
    /// the shot was waiting on leaves now.
    public func hearGraphEvent(_ event: String, from actor: ReferenceKey) {
        GraphShotEvents(owner: self).hear(event, from: actor)
        hearStagger(event, from: actor)
        hearSwing(event, from: actor)
        if let world {
            if event == CombatGraphNames.preHitFrame, actor != .player {
                world.noteGrips(of: actor)
            }
            ScriptedAttackSteps(owner: self, world: world).hear(event, from: actor)
        }
        hearRecoil(event, from: actor)
        hearWeaponDraw(event, from: actor)
    }

    /// The graph's own start and end of a stagger set how long the mark holds.
    private func hearStagger(_ event: String, from actor: ReferenceKey) {
        guard actor != .player else { return }
        switch event {
        case CombatGraphNames.staggerStart:
            let limit = tuning.staggers.maxDuration
            updateBehavior(of: actor) { $0.graphStartedStagger(limit: limit) }
        case CombatGraphNames.staggerStop:
            updateBehavior(of: actor) { $0.graphEndedStagger() }
        default:
            break
        }
    }

    /// Hands graph events to the archers' held shots.
    struct GraphShotEvents {
        unowned let owner: CombatLoopRuntime

        func hear(_ event: String, from actor: ReferenceKey) {
            guard actor != .player, var shot = owner.archers.graphShots[actor] else { return }
            let leaving = shot.hear(event)
            owner.archers.graphShots[actor] = leaving == nil ? shot : nil
            if let leaving {
                owner.world?.fireCombatArrow(leaving)
            }
        }
    }
}
