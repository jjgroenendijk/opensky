// What an Activate asks of the world besides the activation: the reach a target adds, the
// activate action, and when an actor target must be tried later
// (docs/skyrim/ai/activate-procedure.md).

import OpenSkyActorPresentation
import OpenSkyAIPackages
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

struct AIPackageActivateAdapter {
    let seating: AISeatingAdapter
    let packageState: AIPackageStateAdapter

    private static let mapMarkerBase: UInt32 = 0x10
    /// What a map marker without a radius of its own adds.
    private static let mapMarkerReach: Float = 1000
    private static let activateAction = "ActionActivate"

    func extraReach(of reference: ReferenceKey) -> Float {
        let streamer = seating.game.streamer
        guard
            let lookup = streamer.placedRecords,
            let entry = streamer.referenceEntry(key: reference) ?? lookup.entry(for: reference),
            let placed = entry.placedReference
        else { return 0 }
        let own = placed.lightRadius ?? 0
        if placed.base.rawValue == Self.mapMarkerBase {
            return own == 0 ? Self.mapMarkerReach : own
        }
        return lookup.lightRadius(ofBase: placed.base).map { $0 + own } ?? 0
    }

    func playAction(_ actor: ReferenceKey, at target: ReferenceKey) {
        seating.game.idleWorld.idles.fireAction(Self.activateAction, on: actor, target: target)
    }

    /// Whether `actor` cannot activate `target` at this update. A target that sits down or
    /// gets up is made to get up; the player is only waited for.
    func mustWait(for target: ReferenceKey, by actor: ReferenceKey) -> Bool {
        guard packageState.packageMoves.packageReferenceKind(target) == .actor else { return false }
        if target == .player {
            return isChangingSeat(target) || isChangingSeat(actor) || lacksSight(of: target, actor)
        }
        guard isChangingSeat(target) else { return false }
        let furniture = seating.game.furniture
        if furniture.occupancies[target] != nil {
            furniture.stand(target)
        }
        return true
    }

    private func isChangingSeat(_ actor: ReferenceKey) -> Bool {
        switch seating.game.idleWorld.idles.furnitureResolution.uses[actor]?.sitState {
        case .loading, .readyToSit, .readyToStand: true
        case .notSitting, .sitting, nil: false
        }
    }

    private func lacksSight(of target: ReferenceKey, _ actor: ReferenceKey) -> Bool {
        packageState.game.perception.perceptionResolution()
            .pair(observer: actor, target: target)?.hasLineOfSight == false
    }
}
