// The combat groups of a world without a perception runtime: a target is known when an actor
// of the world is aware of it.

import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPerceptionInterface

@MainActor
struct AwareCombatGroups: CombatGroupWorld {
    let world: any CombatLoopWorld

    func record(of target: ReferenceKey, group _: Int) -> CombatTargetRecord {
        let views = world.combatActors().map { world.combatAwareness(of: $0.key, toward: target) }
        guard let place = views.first(where: \.isDetected)?.lastKnownPosition else {
            return CombatTargetRecord()
        }
        return .noticed(at: place)
    }

    func mergeRecords(of _: Int, into _: Int) {}

    func copyRecords(of _: Int, to _: Int) {}

    func notices(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool {
        world.combatAwareness(of: observer, toward: target).state != .unaware
    }

    func playerDetects(_: ReferenceKey) -> Bool {
        true
    }

    func sight(of target: ReferenceKey, by observer: ReferenceKey) -> CombatTargetSight {
        let sees = world.combatAwareness(of: observer, toward: target).isDetected
        return CombatTargetSight(isSeen: sees, isInViewCone: sees)
    }

    func place(of _: ReferenceKey, for _: ReferenceKey) -> CombatTargetPlace {
        CombatTargetPlace()
    }

    func shareSpecialCombat(_: ReferenceKey, _: ReferenceKey) -> Bool {
        false
    }

    func isAngry(_ key: ReferenceKey) -> Bool {
        world.combatHostility(of: key) == .hostile
    }

    func startFlight(of _: ReferenceKey, from _: ReferenceKey) {}

    func isInFlight(_: ReferenceKey) -> Bool {
        false
    }
}
