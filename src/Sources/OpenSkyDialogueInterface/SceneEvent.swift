import Foundation
public import OpenSkyFormatsESM

/// A line a dialogue action selected and marked said.
nonisolated public struct SceneLine: Equatable, Sendable {
    public let speaker: ReferenceKey
    public let topic: FormID
    public let info: FormID
    /// From the voice file when there is one, else from the text.
    public var seconds: Float = Self.defaultSeconds
    /// The actor the speaker looks at, from the action's `HTID` alias.
    public var lookAt: ReferenceKey?
    /// The action's `DEMO` type and `DEVA` value, shown while the response has no emotion.
    public var emotionType: UInt32 = 0
    public var emotionValue: UInt32 = 0
    /// The speaker turns to its listener before the line (action flag 0x8000).
    public var facesTarget = false
    /// False in a scene that is not interruptible: its lines start at any distance.
    public var checksVoiceRange = true

    /// A line with no host to time it.
    public static let defaultSeconds: Float = 3

    public init(
        speaker: ReferenceKey,
        topic: FormID,
        info: FormID,
        seconds: Float = Self.defaultSeconds,
        lookAt: ReferenceKey? = nil
    ) {
        self.speaker = speaker
        self.topic = topic
        self.info = info
        self.seconds = seconds
        self.lookAt = lookAt
    }
}
