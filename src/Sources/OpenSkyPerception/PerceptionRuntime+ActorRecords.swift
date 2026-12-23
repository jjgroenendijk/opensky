// The stored detection records of the pairs the pass does not track all the time: two
// NPCs, worked out only when something asks, and what the player detects
// (docs/skyrim/animation/head-tracking.md#the-default-target).

public import OpenSkyFormatsESM
public import OpenSkyPerceptionInterface
import OpenSkyPhysics

/// The answer one check of a pair gave, and the step it ran in.
nonisolated struct DetectionRecord: Equatable {
    /// The detection value of the check.
    let value: Float
    let step: Int
}

/// The stored answers about NPC targets.
nonisolated struct DetectionRecords {
    var answers: [DetectionPairKey: DetectionRecord] = [:]
    /// The last step in which each pair's check found the target.
    var lastDetected: [DetectionPairKey: Int] = [:]
    /// The questions not answered yet, with the step each was asked in.
    var asked: [DetectionPairKey: Int] = [:]
}

extension PerceptionRuntime {
    /// A record this old still answers, and from half of it on a new check is asked for.
    static let recordSeconds: Float = 2

    private var recordSteps: Int {
        Int(Self.recordSeconds / Self.fixedStepSeconds)
    }

    /// An unused record goes after this long
    /// (docs/skyrim/ai/detection.md#detection-state).
    static let expireSeconds: Float = 30

    /// Whether the last check of the pair found `target`. False without a fresh record.
    public func detects(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool {
        freshRecord(DetectionPairKey(observer: observer, target: target))
            .map { $0.value > 0 } ?? false
    }

    /// Whether the last check of the pair gave 0 or more, the level from which an actor reacts
    /// to a fight or a body (docs/skyrim/dialogue/watching-and-bodies.md#the-detection-pass).
    public func notices(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool {
        freshRecord(DetectionPairKey(observer: observer, target: target))
            .map { $0.value >= 0 } ?? false
    }

    public func secondsSinceDetected(
        _ target: ReferenceKey, by observer: ReferenceKey
    ) -> Float? {
        let key = DetectionPairKey(observer: observer, target: target)
        guard let record = freshRecord(key) else { return nil }
        guard record.value <= 0 else { return 0 }
        return records.lastDetected[key].map {
            Float(stepCount - $0) * Self.fixedStepSeconds
        } ?? .infinity
    }

    /// The pair's record while it still answers. An old or missing one asks for a new check.
    private func freshRecord(_ key: DetectionPairKey) -> DetectionRecord? {
        let record = records.answers[key].flatMap {
            stepCount - $0.step <= recordSteps ? $0 : nil
        }
        if record.map({ stepCount - $0.step > recordSteps / 2 }) ?? true {
            records.asked[key] = records.asked[key] ?? stepCount
        }
        return record
    }

    /// The player detects `target` now. No pass checks what the player detects, so the
    /// answer goes when the record is too old.
    func recordPlayerDetects(_ target: ReferenceKey) {
        let key = DetectionPairKey(observer: .player, target: target)
        records.answers[key] = DetectionRecord(
            value: settings.detectedLevel.value, step: stepCount
        )
    }

    /// What the player detects, as pairs for the conditions.
    var playerPairs: [DetectionPairKey: DetectionPairState] {
        records.answers
            .filter { $0.key.observer == .player && stepCount - $0.value.step <= recordSteps }
            .mapValues { _ in
                var pair = DetectionPairState.unaware
                pair.level = settings.detectedLevel.value
                pair.state = .detected
                pair.levelState = .detected
                pair.secondsSinceDetected = 0
                return pair
            }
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
        if state.breakdown.isPerceiving {
            records.lastDetected[key] = stepCount
        }
        records.asked[key] = nil
    }

    /// Drops the old records, and the questions about pairs that are not loaded.
    func dropOldRecords() {
        records.answers = records.answers.filter { stepCount - $0.value.step <= recordSteps }
        records.asked = records.asked.filter { stepCount - $0.value <= recordSteps }
        let expireSteps = Int(Self.expireSeconds / Self.fixedStepSeconds)
        records.lastDetected = records.lastDetected.filter { stepCount - $0.value <= expireSteps }
    }
}
