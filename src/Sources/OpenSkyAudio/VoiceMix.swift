// Which voices are easier to hear: a voice close to the listener turns the other voices
// down, and the player's dialogue partner moves to its own sound category. Pure; the engine
// applies it. See docs/skyrim/animation/lip-sync.md#what-stops-a-line.

/// Who a voice comes from, as the voice mix sees it.
nonisolated public struct VoiceStanding: Equatable, Sendable {
    /// Where an actor's feet are, whatever model its voice plays through. Nil for a speaker
    /// that is no actor and for a line in the player's head.
    public var feet: SIMD3<Float>?
    /// The player's dialogue partner, or the player's own flat voice.
    public var isDialoguePartner: Bool
    /// A voice with no sound category: only the master level changes it.
    public var hasNoCategory: Bool

    public init(
        feet: SIMD3<Float>? = nil, isDialoguePartner: Bool = false, hasNoCategory: Bool = false
    ) {
        self.feet = feet
        self.isDialoguePartner = isDialoguePartner
        self.hasNoCategory = hasNoCategory
    }
}

nonisolated public struct VoiceMix: Equatable, Sendable {
    /// One playing voice.
    public struct Voice: Equatable, Sendable {
        public let id: Int
        /// Native units from the listener to the speaker's feet; nil for a voice without them,
        /// which is neither near nor far.
        public let distance: Float?
        /// Nil when the file does not tell its length.
        public let secondsLeft: Double?
        /// The player's dialogue partner, or the player's own flat voice.
        public let isDialoguePartner: Bool

        public init(
            id: Int, distance: Float?, secondsLeft: Double?, isDialoguePartner: Bool = false
        ) {
            self.id = id
            self.distance = distance
            self.secondsLeft = secondsLeft
            self.isDialoguePartner = isDialoguePartner
        }

        var isNear: Bool {
            distance.map { $0 <= VoiceMix.highlightDistance } ?? false
        }

        /// The voice leaves the highlighted list just before its audio ends.
        var highlights: Bool {
            !isDialoguePartner && isNear
                && (secondsLeft.map { $0 > VoiceMix.highlightReleaseSeconds } ?? true)
        }

        var isTurnedDown: Bool {
            !isDialoguePartner && distance != nil && !isNear
        }
    }

    public struct Level: Equatable, Sendable {
        /// The gain in the highlight groups.
        public var gain: Float
        /// The share in the dialogue sound category, 0 to 1; the rest is in the other one.
        public var partnerShare: Float

        static let full = Self(gain: 1, partnerShare: 0)
    }

    public static let highlightDistance: Float = 250
    public static let highlightReleaseSeconds = 0.5
    /// 12 dB down, 10^(-12 / 20).
    public static let turnedDownGain: Float = 0.251_189
    static let highlightFadeSeconds: Float = 0.5
    static let partnerFadeSeconds: Float = 1

    /// The gain of the non-highlighted group now.
    public private(set) var othersGain: Float = 1
    private var levels: [Int: Level] = [:]

    public init() {}

    public func level(of id: Int) -> Level {
        levels[id] ?? .full
    }

    /// Gives a voice that starts now its level, with no fade.
    public mutating func start(_ voice: Voice) {
        levels[voice.id] = Level(
            gain: voice.isTurnedDown ? othersGain : 1,
            partnerShare: voice.isDialoguePartner ? 1 : 0
        )
    }

    /// Moves every voice towards its level. A voice that is not in `voices` is forgotten.
    public mutating func advance(_ voices: [Voice], seconds: Float) {
        let target = voices.contains(where: \.highlights) ? Self.turnedDownGain : 1
        othersGain = Self.fade(othersGain, to: target, seconds: seconds)
        let known = levels
        levels = [:]
        for voice in voices {
            guard var level = known[voice.id] else {
                start(voice)
                continue
            }
            level.gain = Self.fade(
                level.gain, to: voice.isTurnedDown ? target : 1, seconds: seconds
            )
            level.partnerShare = SoundCategoryMix.ramp(
                level.partnerShare, to: voice.isDialoguePartner ? 1 : 0, seconds: seconds,
                spans: (down: Self.partnerFadeSeconds, up: Self.partnerFadeSeconds)
            )
            levels[voice.id] = level
        }
    }

    /// The whole change between the two group levels takes `highlightFadeSeconds`.
    private static func fade(_ gain: Float, to target: Float, seconds: Float) -> Float {
        let span = highlightFadeSeconds / (1 - turnedDownGain)
        return SoundCategoryMix.ramp(
            gain, to: target, seconds: seconds, spans: (down: span, up: span)
        )
    }
}
