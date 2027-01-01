// What one observer sees of one target, and the state that weighs it.
// See docs/skyrim/ai/detection.md.

import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import simd

extension PerceptionRuntime {
    /// The first body point the observer has a clear line to. The rays are the expensive
    /// half, so a target past the range costs none.
    func sightPoint(
        of target: PerceptionTarget, from observer: PerceptionObserver, distance: Float,
        world: any PerceptionWorld
    ) -> ActorBodyPoint? {
        // The range of a sight line is shorter to the sides and behind the observer.
        let share = PerceptionSight.sightRangeShare(
            degreesOffFacing: PerceptionSight.degreesOffFacing(observer: observer, target: target),
            isExterior: observer.isExterior
        )
        let reach = DetectionFormula.maximumDistance(
            settings: settings, isExterior: observer.isExterior, isFlying: observer.isFlying
        ) * share
        guard distance < reach else { return nil }
        let isFull = target.key == .player || observer.key == .player
            || observer.combatTarget == target.key
        return ActorBodyPoints.sweep(isFull: isFull).first { point in
            lineOfSightQueryCount += 1
            return world.perceptionHasLineOfSight(from: observer.eye, to: target.body[point])
        }
    }

    nonisolated static func observerState(
        _ observer: PerceptionObserver, judging target: PerceptionTarget
    ) -> DetectionObserverState {
        var state = DetectionObserverState(
            isAlert: observer.combatTarget != nil,
            isSleeping: observer.isSleeping,
            isFlying: observer.isFlying,
            blindness: observer.blindness,
            isFightingAnother: observer.combatTarget.map { $0 != target.key } ?? false
        )
        state.hasNightEye = observer.hasNightEye
        state.ambush = observer.ambush.map { $0.contains(target) ? .target : .other }
        return state
    }
}
