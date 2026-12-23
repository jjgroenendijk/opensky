public import OpenSkyFormatsESM
public import OpenSkyPerceptionInterface

/// What the world adapters use of `PerceptionRuntime`.
public protocol PerceptionRuntimePort: AnyObject, DetectionObserving {
    func noteAttack(by target: ReferenceKey)
    func reveal(_ target: ReferenceKey, to observer: ReferenceKey)
    func noteSoundEvent(owner: ReferenceKey, level: Float, at position: SIMD3<Float>)
    func noteSummon(by caster: ReferenceKey, at position: SIMD3<Float>)
    func soundEvent(of owner: ReferenceKey) -> DetectionSoundEvent?
    func observersDetecting(_ target: ReferenceKey) -> [ReferenceKey]
    /// The stored answer about an NPC `target`. An old or missing one asks for a new check.
    func detects(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool
    /// As `detects`, but a value of 0 is enough.
    func notices(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool
    /// The pairs that wait for a check.
    var askedActorPairs: Set<DetectionPairKey> { get }
    var settings: DetectionSettings { get }
    func state(observer: ReferenceKey, target: ReferenceKey) -> DetectionPairState
}
