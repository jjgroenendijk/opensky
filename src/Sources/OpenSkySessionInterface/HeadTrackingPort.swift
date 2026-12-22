public import OpenSkyFormatsESM

/// What the world adapters use of `HeadTrackingCoordinator`.
public protocol HeadTrackingPort: AnyObject {
    func setHeadTracking(_ enabled: Bool, for actor: ReferenceKey)
    func setLookTarget(
        _ target: ReferenceKey?,
        for actor: ReferenceKey,
        seconds: Float?,
        dialogue: Bool
    )
    /// Holds the actor's eye on the stranger it warns, above a script target. Once
    /// `seconds` pass, the stranger gives way to any other look target; nil holds on.
    func setWarningLookTarget(_ target: ReferenceKey, for actor: ReferenceKey, seconds: Float?)
    /// The target the actor looks at when nothing stronger holds its eye; nil clears it.
    func setDefaultLookTarget(_ target: ReferenceKey?, for actor: ReferenceKey)
    var isEnabled: Bool { get set }
    /// How far the actor's head is turned on top of its clip, in radians. Positive is left.
    func headTurn(of actor: ReferenceKey) -> Float
    /// The actor's graph tracks with its head now, and a target `angle` radians from the front
    /// of its posed head is out of reach. Near the limit the state `before` stays.
    func isLookOutOfRange(angle: Float, before: Bool, for actor: ReferenceKey) -> Bool
    /// The actor's dialogue target is the player, as during a greeting.
    func talksWithPlayer(_ actor: ReferenceKey) -> Bool
    func tick(deltaTime: Float)
}

/// The default arguments a protocol requirement cannot carry.
extension HeadTrackingPort {
    public func setLookTarget(_ target: ReferenceKey?, for actor: ReferenceKey, dialogue: Bool) {
        setLookTarget(target, for: actor, seconds: nil, dialogue: dialogue)
    }

    public func setLookTarget(_ target: ReferenceKey?, for actor: ReferenceKey, seconds: Float?) {
        setLookTarget(target, for: actor, seconds: seconds, dialogue: false)
    }

    public func setLookTarget(_ target: ReferenceKey?, for actor: ReferenceKey) {
        setLookTarget(target, for: actor, seconds: nil, dialogue: false)
    }
}
