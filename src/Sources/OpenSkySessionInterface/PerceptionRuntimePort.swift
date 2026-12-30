public import OpenSkyFormatsESM
public import OpenSkyPerceptionInterface

/// What the world adapters use of `PerceptionRuntime`.
public protocol PerceptionRuntimePort: AnyObject, DetectionObserving {
    func noteAttack(by target: ReferenceKey, on victim: ReferenceKey)
    /// What a combat group knows of a target on its list.
    func combatRecord(of target: ReferenceKey, group: Int) -> CombatTargetRecord
    func mergeCombatRecords(of incoming: Int, into receiver: Int)
    func copyCombatRecords(of group: Int, to other: Int)
    func reveal(_ target: ReferenceKey, to observer: ReferenceKey)
    func noteSoundEvent(owner: ReferenceKey, level: Float, at position: SIMD3<Float>)
    /// The sound of a swing, a shot, or a cast. It counts for 5 seconds.
    func noteActionSound(owner: ReferenceKey, level: Float)
    /// `level` is the casting sound level of the effect record.
    func noteCast(by caster: ReferenceKey, level: UInt32, at feet: SIMD3<Float>)
    func noteSummon(by caster: ReferenceKey, at position: SIMD3<Float>)
    func soundEvent(of owner: ReferenceKey) -> DetectionSoundEvent?
    func observersDetecting(_ target: ReferenceKey) -> [ReferenceKey]
    /// The stored answer about an NPC `target`. An old or missing one asks for a new check.
    func detects(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool
    /// As `detects`, but a value of 0 is enough.
    func notices(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool
    /// Whether `target` was in the view cone, on a clear line, at the last check. False
    /// without a fresh one, and an old or missing one asks for a new check.
    func hasInSight(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool
    /// Whether the newest check of the pair is at most two seconds old.
    func hasFreshCheck(of target: ReferenceKey, by observer: ReferenceKey) -> Bool
    /// How long ago `observer` last detected an NPC `target`: 0 while it does, and infinity
    /// when it did not lately. Nil until the check this asks for has run.
    func secondsSinceDetected(_ target: ReferenceKey, by observer: ReferenceKey) -> Float?
    /// The pairs that wait for a check.
    var askedActorPairs: Set<DetectionPairKey> { get }
    var settings: DetectionSettings { get }
    func state(observer: ReferenceKey, target: ReferenceKey) -> DetectionPairState
    /// The body point the newest check of `observer` had a clear line to. Nil without one,
    /// and while the fighters that hunt `target` do not count it as noticed.
    func clearSightPoint(of target: ReferenceKey, by observer: ReferenceKey) -> ActorBodyPoint?
}
