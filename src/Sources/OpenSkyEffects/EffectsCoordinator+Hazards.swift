// The models, lights, and sounds of the live hazards.
// See docs/skyrim/magic/hazard-looks.md.

import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyRendering
import simd

/// What the looks ask of the effect graphs.
@MainActor
struct HazardGraphs {
    let status: (LiveHazard) -> EffectGraphStatus
    /// Sends `StopEffect`; false when the graph does not take it.
    let raiseStop: (LiveHazard) -> Bool
}

/// The hazards that show, with those that play their end.
struct HazardLooks {
    /// The light level that goes in each update of the end.
    nonisolated static let lightLossPerUpdate: Float = 0.1

    private(set) var live: [LiveHazard] = []
    private var stops: [Int: EffectGraphStop] = [:]
    private var made = 0

    /// Brings the looks in line with `hazards`, over `seconds`.
    mutating func step(
        _ hazards: [ShownHazard], seconds: Float, graphs: HazardGraphs
    ) -> HazardLookChanges {
        var changes = HazardLookChanges()
        var waiting = Dictionary(hazards.map { ($0.id, $0) }) { first, _ in first }
        var next: [LiveHazard] = []
        for var hazard in live {
            if stops[hazard.instanceID] == nil, let now = waiting.removeValue(forKey: hazard.id) {
                if graphs.status(hazard) == .running(ended: true) {
                    changes.stopped.append(hazard.shown)
                    changes.ended.append(hazard.id)
                    continue
                }
                hazard.shown = now
                next.append(hazard)
                continue
            }
            if stops[hazard.instanceID] == nil {
                changes.stopped.append(hazard.shown)
            }
            if ends(&hazard, seconds: seconds, graphs: graphs) {
                stops[hazard.instanceID] = nil
            } else {
                next.append(hazard)
            }
        }
        for hazard in hazards where waiting[hazard.id] != nil {
            made += 1
            next.append(LiveHazard(number: made, shown: hazard))
            changes.started.append(hazard)
        }
        live = next
        return changes
    }

    /// Steps the end of a hazard that is gone. True when its model goes now.
    private mutating func ends(
        _ hazard: inout LiveHazard, seconds: Float, graphs: HazardGraphs
    ) -> Bool {
        guard hazard.shown.playsEnd else { return true }
        var stop = stops[hazard.instanceID] ?? EffectGraphStop()
        let shown = hazard
        if
            stop.ends(
                after: seconds, graph: graphs.status(shown),
                raiseStop: { graphs.raiseStop(shown) }
            )
        {
            return true
        }
        stops[hazard.instanceID] = stop
        if seconds > 0 {
            hazard.lightLoss += Self.lightLossPerUpdate
        }
        return false
    }
}

extension EffectsCoordinator {
    /// Shows `hazards` and lets those that are gone play their end.
    public func showHazards(_ hazards: [ShownHazard], seconds: Float) -> HazardLookChanges {
        hazardLooks.step(hazards, seconds: seconds, graphs: HazardGraphs(
            status: { [weak posing] hazard in
                guard let model = hazard.shown.look.model else { return .noGraph }
                return posing?.graphStatus(ofEffect: hazard.instanceID, model: model) ?? .noGraph
            },
            raiseStop: { [weak posing] in
                posing?.raise(EffectGraphStop.stopEvent, onEffect: $0.instanceID) ?? false
            }
        ))
    }

    /// The hazards that show now, those that play their end too.
    public var hazards: [LiveHazard] {
        hazardLooks.live
    }

    var hazardModels: [VisualEffectModel] {
        hazards.compactMap { hazard in
            hazard.shown.look.model.map {
                var model = VisualEffectModel(
                    path: $0, transform: hazard.shown.transform, instanceID: hazard.instanceID
                )
                model.addOns = .whenFlagged
                return model
            }
        }
    }
}
