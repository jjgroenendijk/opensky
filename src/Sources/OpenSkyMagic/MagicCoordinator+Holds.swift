// The held archetypes: Telekinesis floats loose bodies, Grab Actor lifts an actor, and
// Guide lays a hazard trail. Each lives as long as its effect;
// the rules live in `MagicHoldCore`. See docs/skyrim/magic/archetypes.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import simd

extension MagicCoordinator.HoldEffects {
    func performHold(_ action: MagicWorldAction) {
        let caster = action.caster ?? action.target.key
        switch action.archetype {
        case .telekinesis:
            grabBodies(MagicHold(kind: .telekinesis, caster: caster, action: action))
        case .grabActor:
            grabActor(MagicHold(kind: .grabActor, caster: caster, action: action))
        case .guide:
            layGuideTrail(MagicHold(kind: .guide, caster: action.target.key, action: action))
        default:
            break
        }
    }

    /// The effect that kept a hold is over.
    func endHold(of action: MagicWorldAction) {
        guard let index = coordinator.holds.firstIndex(where: { $0.isKept(by: action) }) else {
            return
        }
        release(coordinator.holds.remove(at: index))
    }

    /// Steers what is held. A hold that is lost takes its effect with it.
    func advanceHolds(delta: Float) {
        guard delta.isFinite, delta > 0 else { return }
        for index in coordinator.holds.indices {
            coordinator.holds[index] = steered(coordinator.holds[index], delta: delta)
        }
        for hold in coordinator.holds where hold.isLost {
            endEffect(of: hold)
        }
    }

    /// Ends the effect that keeps `hold`. The spell goes on, so its next hit starts anew.
    func endEffect(of hold: MagicHold) {
        coordinator.withEffects { runtime in
            _ = runtime.dispel(on: hold.carrier) { $0.sequence == hold.sequence }
        }
    }

    /// The body the player's Telekinesis holds: Papyrus `Game.GetPlayerGrabbedRef`.
    var playerGrabbedReference: ReferenceKey? {
        coordinator.holds.first { $0.kind == .telekinesis && $0.caster == .player }?.held.first?.key
    }

    /// Whether a running Grab Actor holds `key`, which keeps it from acting.
    func isGrabbed(_ key: ReferenceKey) -> Bool {
        coordinator.holds.contains {
            $0.kind == .grabActor && $0.held.contains(MagicHeldObject(key))
        }
    }

    func store(_ hold: MagicHold) {
        coordinator.holds.removeAll {
            $0.sequence == hold.sequence && $0.carrier.key == hold.carrier.key
        }
        coordinator.holds.append(hold)
    }

    func conditions(of hold: MagicHold, holdOn key: ReferenceKey) -> Bool {
        guard let holder = coordinator.world.actorValueHolder(for: key) else { return false }
        return coordinator.withEffects {
            $0.effectConditionsHold(hold.effect, on: holder, facing: hold.caster)
        } ?? false
    }

    // MARK: - Guide

    /// "Creates a trail of Hazard objects from the caster to the nearest quest target."
    /// Without a trail the effect ends, so the next renewal searches again.
    private func layGuideTrail(_ hold: MagicHold) {
        guard let hazard = coordinator.associatedItem(of: hold.effect) else { return }
        switch coordinator.world.guidePath(for: hold.caster) {
        case .noMarker:
            tellPlayer(.guideNoMarker, caster: hold.caster)
            endEffect(of: hold)
        case .noPath:
            tellPlayer(.guideNoPath, caster: hold.caster)
            endEffect(of: hold)
        case let .path(points):
            let trail = MagicHoldCore.trail(
                along: points, spacing: coordinator.holdSettings.guideSpacing,
                limit: coordinator.holdSettings.guideWaypoints
            )
            for point in trail {
                coordinator.world.placeHazard(
                    ReferenceKey(resolved: hazard), at: point.position, along: point.direction,
                    madeBy: HazardMaker(actor: hold.caster, effect: hold.effect)
                )
            }
            store(hold)
        }
    }

    // MARK: - Release

    func release(_ hold: MagicHold) {
        switch hold.kind {
        case .telekinesis:
            letGoOfBodies(hold)
        case .grabActor:
            throwActor(hold)
        case .guide:
            coordinator.pendingCommands.append(.endHazards(
                HazardMaker(actor: hold.caster, effect: hold.effect)
            ))
        }
    }

    /// Whether the player holds anything, which refuses the start of these two spells.
    var playerHoldsSomething: Bool {
        coordinator.world.bodyHolds.playerHandHolds || coordinator.holds.contains {
            $0.caster == .player && ($0.kind == .telekinesis || $0.kind == .grabActor)
        }
    }

    /// An effect that a renewal makes first lets go of whatever the caster holds.
    func emptyGrip(of caster: ReferenceKey) {
        if caster == .player {
            coordinator.world.bodyHolds.emptyPlayerHand()
        }
        for hold in coordinator.holds
            where hold.caster == caster && hold.kind != .guide
        {
            endEffect(of: hold)
        }
    }

    func tellPlayer(_ notice: CastNoticeText, caster: ReferenceKey) {
        guard caster == .player else { return }
        coordinator.pendingCommands.append(.notice(coordinator.texts.castNotices[notice]))
    }

    /// Raises or lowers a flag actor value by one, as a held effect would.
    func setHeldFlag(_ index: Int32, on key: ReferenceKey, by change: Float) {
        guard let holder = coordinator.world.actorValueHolder(for: key) else { return }
        coordinator.effects?.values.addModifier(change, to: .temporary, at: index, on: holder)
    }
}
