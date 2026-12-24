// How one dialogue line is voiced: with or without its lip track, and through which
// output model. See docs/skyrim/dialogue/runtime.md (response flags).

public import OpenSkyFormatsESM

nonisolated public struct SpokenLineOptions: Equatable, Sendable {
    public static let standard = Self()

    /// False for an `INFO` with `ENAM` `0x800`: the mouth does not move.
    public var lipSync = true
    /// The `INFO` `ONAM` output model, used when `ENAM` `0x2000` is set.
    public var outputModel: FormID?
    /// `fSpeechDelay`: seconds the voice starts after the lip track, before the track's lead.
    public var speechDelay: Double = 0
    /// Set for a line whose end follows the speech timer: the audio length plus this
    /// padding, counted from when the file loaded. The audio plays on past it. Nil ends
    /// the line with its audio (docs/skyrim/animation/lip-sync.md#how-long-a-line-lasts).
    public var timerPadding: Double?
    /// Set when the line must not start outside its output model's range of the listener
    /// (docs/skyrim/animation/lip-sync.md#what-stops-a-line).
    public var checksRange = false
    /// The line plays in the player's head: at full volume, without a place, and at once.
    public private(set) var isInPlayersHead = false

    public init(
        lipSync: Bool = true, outputModel: FormID? = nil, speechDelay: Double = 0,
        timerPadding: Double? = nil
    ) {
        self.lipSync = lipSync
        self.outputModel = outputModel
        self.speechDelay = speechDelay
        self.timerPadding = timerPadding
    }

    /// The options the response flags of `info` ask for.
    public init(_ info: TopicInfo) {
        lipSync = !info.flags.contains(.noLipFile)
        outputModel = info.flags.contains(.hasAudioOutputOverride) ? info.audioOutputOverride : nil
    }

    /// These options for a line without a place in the world. No face and no distance
    /// belong to it, so it does not wait for a lip track and has no range.
    public func inPlayersHead() -> Self {
        var options = self
        options.isInPlayersHead = true
        options.lipSync = false
        options.checksRange = false
        return options
    }

    /// These options for a line that follows the speech timer: the audio waits `delay`
    /// after the lips, and the line ends `padding` after the audio length. A negative or
    /// broken setting counts as 0.
    public func timed(speechDelay delay: Float, padding: Float) -> Self {
        var options = self
        options.speechDelay = Double(delay.isFinite ? max(delay, 0) : 0)
        options.timerPadding = Double(padding.isFinite ? max(padding, 0) : 0)
        return options
    }
}

/// What happens to a line that `speak` accepted.
nonisolated public enum SpokenLineEvent: Equatable, Sendable {
    /// The sound of a part started, or a part with no usable file was passed.
    case partStarted
    /// The last part is over.
    case ended
    /// The line was stopped, or dropped while its voice still loaded.
    case cut
    /// The last part has no usable file.
    case failed
}
