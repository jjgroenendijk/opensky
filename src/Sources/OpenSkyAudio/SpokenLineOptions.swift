// How one dialogue line is voiced: with or without its lip track, and through which
// output model. See docs/engine/dialogue.md (response flags).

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
    /// the line with its audio (docs/engine/lip-sync.md#how-long-a-line-lasts).
    public var timerPadding: Double?
    /// Set when the line must not start outside its output model's range of the listener
    /// (docs/engine/lip-sync.md#what-stops-a-line).
    public var checksRange = false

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
}
