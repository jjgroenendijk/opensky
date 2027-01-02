// Who sees the attacks and killings of a `FakeCombatWorld`: only those a test sets.

public import OpenSkyCombat
public import OpenSkyFormatsESM

@MainActor
public final class FakeCombatWitnesses: CombatWitnessWorld {
    public var crowd: [ReferenceKey] = []
    /// A witness without facts still waits for its checks.
    public var facts: [ReferenceKey: CombatWitnessFacts] = [:]
    public var reports = true
    public private(set) var angry: [ReferenceKey] = []
    public private(set) var laterCharges: [ReferenceKey] = []
    public private(set) var speakers: [ReferenceKey] = []

    init() {}

    public func isEvent(_: CombatWitnessEvent) -> Bool {
        reports
    }

    public func witnesses(of _: CombatWitnessEvent) -> [ReferenceKey] {
        crowd
    }

    public func facts(
        of witness: ReferenceKey, about _: CombatWitnessEvent
    ) -> CombatWitnessFacts? {
        facts[witness]
    }

    public func turnAngry(_ witness: ReferenceKey) {
        angry.append(witness)
    }

    public func chargeLater(_: ReferenceKey, by witness: ReferenceKey) {
        laterCharges.append(witness)
    }

    public func sayFriendDied(_ witness: ReferenceKey) {
        speakers.append(witness)
    }
}
