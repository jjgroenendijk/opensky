import Foundation
public import OpenSkyFormatsESM

/// The `DEMO` type and `DEVA` value of a scene action, which a scene gives its actor.
nonisolated public struct SceneEmotion: Equatable, Sendable {
    public let type: UInt32
    public let value: UInt32

    public init(type: UInt32, value: UInt32) {
        self.type = type
        self.value = value
    }
}

/// A line a dialogue action selected and marked said.
nonisolated public struct SceneLine: Equatable, Sendable {
    public let speaker: ReferenceKey
    public let topic: FormID
    public let info: FormID
    /// From the voice file when there is one, else from the text.
    public var seconds: Float = Self.defaultSeconds
    /// The actor the speaker looks at, from the action's `HTID` alias.
    public var lookAt: ReferenceKey?
    /// The speaker's body turns to its listener during the line (action flag 0x8000).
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
