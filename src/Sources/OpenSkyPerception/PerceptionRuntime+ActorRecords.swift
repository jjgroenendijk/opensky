// The stored detection records of two NPCs, worked out only when something asks
// (docs/skyrim/animation/head-tracking.md#the-default-target).

public import OpenSkyFormatsESM
public import OpenSkyPerceptionInterface

/// The answer one check of a pair gave, and the step it ran in.
nonisolated struct DetectionRecord: Equatable {
    /// The detection value of the check.
    let value: Float
    let step: Int
}

/// The stored answers about NPC targets.
nonisolated struct DetectionRecords {
    var answers: [DetectionPairKey: DetectionRecord] = [:]
    /// The questions not answered yet, with the step each was asked in.
    var asked: [DetectionPairKey: Int] = [:]
}

extension PerceptionRuntime {
    /// A record this old still answers, and from half of it on a new check is asked for.
    static let recordSeconds: Float = 2

    private var recordSteps: Int {
        Int(Self.recordSeconds / Self.fixedStepSeconds)
    }

    /// Whether the last check of the pair found `target`. False without a fresh record.
    public func detects(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool {
        recordedValue(of: target, by: observer).map { $0 > 0 } ?? false
    }

    /// Whether the last check of the pair gave 0 or more, the level from which an actor reacts
    /// to a fight or a body (docs/skyrim/dialogue/watching-and-bodies.md#the-detection-pass).
    public func notices(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool {
        recordedValue(of: target, by: observer).map { $0 >= 0 } ?? false
    }

    private func recordedValue(of target: ReferenceKey, by observer: ReferenceKey) -> Float? {
        let key = DetectionPairKey(observer: observer, target: target)
        guard let record = records.answers[key], stepCount - record.step <= recordSteps else {
            records.asked[key] = records.asked[key] ?? stepCount
            return nil
        }
        if stepCount - record.step > recordSteps / 2 {
            records.asked[key] = records.asked[key] ?? stepCount
        }
        return record.value
    }

    /// The pairs that wait for a check.
    public var askedActorPairs: Set<DetectionPairKey> {
        Set(records.asked.keys)
    }

    func store(_ state: DetectionPairState, for key: DetectionPairKey) {
        guard key.target != .player else { return }
        records.answers[key] = DetectionRecord(
            value: state.breakdown.value,
            step: stepCount
        )
        records.asked[key] = nil
    }

    /// Drops the old records, and the questions about pairs that are not loaded.
    func dropOldRecords() {
        records.answers = records.answers.filter { stepCount - $0.value.step <= recordSteps }
        records.asked = records.asked.filter { stepCount - $0.value <= recordSteps }
    }
}
