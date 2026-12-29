// What a real perception runtime tells the combat groups, for a fight that joins the two.

@testable import OpenSkyCombat
import OpenSkyFormatsESM
import OpenSkyPerception
import OpenSkyPerceptionInterface

/// The groups of one place, where nobody is out of reach.
@MainActor
struct PerceivedCombatGroups: CombatGroupWorld {
    let perception: PerceptionRuntime

    func record(of target: ReferenceKey, group: Int) -> CombatTargetRecord {
        perception.combatRecord(of: target, group: group)
    }

    func mergeRecords(of incoming: Int, into receiver: Int) {
        perception.mergeCombatRecords(of: incoming, into: receiver)
    }

    func copyRecords(of group: Int, to other: Int) {
        perception.copyCombatRecords(of: group, to: other)
    }

    func notices(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool {
        perception.notices(target, by: observer)
    }

    func playerDetects(_: ReferenceKey) -> Bool {
        true
    }

    func sight(of target: ReferenceKey, by observer: ReferenceKey) -> CombatTargetSight {
        let pair = perception.state(observer: observer, target: target)
        return CombatTargetSight(
            isSeen: pair.hasLineOfSight && pair.isInViewCone, isInViewCone: pair.isInViewCone
        )
    }

    func place(of _: ReferenceKey, for _: ReferenceKey) -> CombatTargetPlace {
        CombatTargetPlace()
    }

    func shareSpecialCombat(_: ReferenceKey, _: ReferenceKey) -> Bool {
        false
    }

    func isAngry(_: ReferenceKey) -> Bool {
        true
    }

    func startFlight(of _: ReferenceKey, from _: ReferenceKey) {}

    func isInFlight(_: ReferenceKey) -> Bool {
        false
    }
}
