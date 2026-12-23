public import OpenSkyFormatsESM

/// What the world adapters use of `FaceMorphCoordinator`.
public protocol FaceMorphPort: AnyObject {
    /// The actor's conversation ended, and the emotion of its last line with it.
    func clearEmotion(on actor: FormID)
    /// The actor's line is over. Its emotion stays on the mood shape.
    func endLine(on actor: FormID)
    /// The emotion value each speaking face shows now, 0 to 100.
    var emotionValues: [FormID: Int] { get }
    func showEmotion(
        _ emotion: TopicInfo.ResponseEmotion,
        value: UInt32,
        on actor: FormID,
        time: (now: Float, seconds: Float?)
    )
    /// The emotion a scene gives `actor`, shown while its line has none. Nil: the actor
    /// left the scene, and its last line's emotion goes too.
    func setSceneEmotion(_ emotion: TopicInfo.ResponseEmotion?, value: UInt32, on actor: FormID)
    func tick(now: Float)
    /// Gives one face `seconds` of real time while a menu pauses the others.
    func tickInMenu(_ actor: FormID, seconds: Float)
}

/// The default arguments a protocol requirement cannot carry.
extension FaceMorphPort {
    public func showEmotion(
        _ emotion: TopicInfo.ResponseEmotion,
        value: UInt32,
        on actor: FormID,
        now: Float,
        seconds: Float? = nil
    ) {
        showEmotion(emotion, value: value, on: actor, time: (now, seconds))
    }
}
