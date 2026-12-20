// What each speaker's last conversation opened with, and how long talking to the
// speaker again goes on from it. See docs/skyrim/dialogue/runtime.md#talking-again.

public import OpenSkyDialogueInterface
public import OpenSkyFormatsESM

nonisolated public struct DialogueGreetingMemory: Equatable, Sendable {
    /// The response a conversation opened with, and when its two timers run out.
    public struct Opening: Equatable, Sendable {
        public let info: FormID?
        public let greetingEnds: Double
        public let exclusiveEnds: Double
    }

    /// A speaker's normal greeting pick, with the flags that pick its timer.
    public struct Pick: Equatable, Sendable {
        public let info: FormID
        /// The pick's branch is blocking or exclusive, or the speaker has an exclusive one.
        public let onExclusiveTimer: Bool
        /// The pick has info flag `0x40`.
        public let invisibleContinue: Bool

        public init(info: FormID, onExclusiveTimer: Bool, invisibleContinue: Bool = false) {
            self.info = info
            self.onExclusiveTimer = onExclusiveTimer
            self.invisibleContinue = invisibleContinue
        }
    }

    public private(set) var openings: [ReferenceKey: Opening] = [:]

    public init() {}

    /// Whether a conversation with `speaker` at `now`, whose normal greeting pick is
    /// `pick`, goes on from the stored response without saying it again.
    public func resumes(_ speaker: ReferenceKey, pick: Pick, now: Double) -> Bool {
        guard let opening = openings[speaker], opening.info == pick.info else { return false }
        guard pick.onExclusiveTimer else { return now < opening.greetingEnds }
        return !pick.invisibleContinue && now < opening.exclusiveEnds
    }

    /// Stores what a conversation that did not resume opened with, and resets both
    /// timers.
    public mutating func opened(
        _ speaker: ReferenceKey,
        with info: FormID?,
        now: Double,
        timers: SpeechTimerSettings
    ) {
        openings[speaker] = Opening(
            info: info,
            greetingEnds: now + Double(timers.greetingSeconds),
            exclusiveEnds: now + Double(timers.exclusiveGreetingSeconds)
        )
    }
}
