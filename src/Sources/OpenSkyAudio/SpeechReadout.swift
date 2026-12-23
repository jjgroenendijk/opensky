// What the speech system says and said, for the `state speech` read.

public import OpenSkyFormatsESM

/// One line a speaker is saying now.
nonisolated public struct SpeechLineReadout: Equatable, Sendable {
    public var speaker: ReferenceKey
    public var file: String
    /// `loading`, `lips` (the lips move, the audio waits out its delay), or `playing`.
    public var state: String
    /// Seconds since the lip track went on the face, by frame time; nil without a track.
    public var lipSeconds: Double?
    /// The track's lead and `fSpeechDelay`: the audio starts this long after the lips.
    public var audioDelay: Double
    /// The audio source's own position; nil before the audio starts.
    public var audioSeconds: Double?
    public var audioLength: Double?

    public init(speaker: ReferenceKey, file: String, state: String) {
        self.speaker = speaker
        self.file = file
        self.state = state
        audioDelay = 0
    }

    /// How far the lips run ahead of where the game puts them for this audio position,
    /// in seconds. The game keeps 0; one lip frame is 1/30 s.
    public var lipDrift: Double? {
        guard let lipSeconds, let audioSeconds else { return nil }
        return lipSeconds - audioDelay - audioSeconds
    }
}

/// A line that ended, and why.
nonisolated public struct SpeechEndReadout: Equatable, Sendable {
    /// `finished` (the audio played to its end), `timer` (the speech timer ran out and the
    /// audio plays on), `stopped` (cut), `failed`, or `outOfRange` (never started).
    public var reason: String
    public var speaker: ReferenceKey
    public var file: String?
    public var playedSeconds: Double?
    public var audioLength: Double?
    /// The render animation time it ended.
    public var time: Float

    public init(
        reason: String, speaker: ReferenceKey, file: String?, playedSeconds: Double? = nil,
        audioLength: Double? = nil, time: Float
    ) {
        self.reason = reason
        self.speaker = speaker
        self.file = file
        self.playedSeconds = playedSeconds
        self.audioLength = audioLength
        self.time = time
    }
}

nonisolated public struct SpeechReadout: Equatable, Sendable {
    public var lines: [SpeechLineReadout] = []
    /// Newest last.
    public var ended: [SpeechEndReadout] = []
    public var lastError: String?

    public init() {}

    /// How many ended lines the readout keeps.
    public static let endedLimit = 32
}

/// Where an actor is in its line.
nonisolated public struct SpeechMoment: Equatable, Sendable {
    /// The voice file of the line it says, counted from 0.
    public let file: Int
    /// The file loads, moves the lips, or sounds. False in the pause after it.
    public let isTalking: Bool

    public init(file: Int, isTalking: Bool) {
        self.file = file
        self.isTalking = isTalking
    }
}
