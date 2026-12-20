// Region sounds: a looping sound plays as a steady bed while it may play, and at a
// random interval the one-shots roll their chance in order and the first hit plays.
// See docs/skyrim/audio/world-sfx.md#region-sounds.

import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// One region sound with what its SNDR says about it.
nonisolated public struct RegionSound: Equatable, Sendable {
    public let entry: AmbienceBed.Entry
    /// `SNDR` `LNAM` asks for a loop or an envelope.
    public let loops: Bool
    /// The `SNDR` CTDA conditions, run on the player.
    public let conditions: [Condition]

    public init(entry: AmbienceBed.Entry, loops: Bool, conditions: [Condition] = []) {
        self.entry = entry
        self.loops = loops
        self.conditions = conditions
    }
}

/// What the director does next, by sound FormID.
nonisolated public struct RegionSoundCommands: Equatable, Sendable {
    /// Loops of an old bed, stopped at once.
    public var stopLoops: [FormID] = []
    /// Loops that may no longer play, faded out over `fadeSeconds`.
    public var fadeLoops: [FormID] = []
    public var fadeSeconds: Float = 0
    public var startLoops: [FormID] = []
    public var oneShot: FormID?

    public init() {}
}

nonisolated public struct RegionSoundScheduler: Equatable, Sendable {
    /// Seconds between two rolls. [WARNING] Provisional: no open source gives Skyrim's
    /// interval, so this is Morrowind's, from OpenMW's fallback settings.
    static let rollInterval: ClosedRange<Float> = 1 ... 5
    /// The game checks which loops may play at most this often.
    public static let loopCheckInterval: Float = 0.5
    /// A loop that may no longer play fades out over this long, while others may play.
    public static let loopFadeOutSeconds: Float = 8
    /// When no sound may play any more, the loops fade out over this long.
    public static let emptyListFadeSeconds: Float = 0.3
    /// A region loop fades in over this long.
    public static let loopFadeInSeconds: Float = 6

    public private(set) var sounds: [RegionSound] = []
    /// The loops asked to play, in bed order.
    public private(set) var playingLoops: [FormID] = []
    private var random: SplitMix64
    private var untilRoll: Float = 0
    private var untilLoopCheck: Float = 0

    public init(seed: UInt64 = SplitMix64.increment) {
        random = SplitMix64(seed: seed)
        untilRoll = nextInterval()
    }

    /// A new bed stops every loop of the old one, then starts the loops that may play.
    public mutating func replace(
        _ sounds: [RegionSound],
        mayPlay: (RegionSound) -> Bool
    ) -> RegionSoundCommands {
        var commands = RegionSoundCommands()
        commands.stopLoops = playingLoops
        playingLoops = []
        self.sounds = sounds
        commands.startLoops = refreshLoops(mayPlay: mayPlay).startLoops
        untilLoopCheck = Self.loopCheckInterval
        return commands
    }

    /// Stops every loop, as turning ambience off does. The bed stays wanted.
    public mutating func stopAll() -> [FormID] {
        defer { playingLoops = [] }
        return playingLoops
    }

    /// Checks the loops every `loopCheckInterval`, and on a roll rolls the one-shots
    /// that may play.
    public mutating func advance(
        deltaTime: Float,
        mayPlay: (RegionSound) -> Bool
    ) -> RegionSoundCommands {
        let step = max(0, deltaTime)
        untilRoll -= step
        untilLoopCheck -= step
        var commands = RegionSoundCommands()
        if untilLoopCheck <= 0 {
            untilLoopCheck = Self.loopCheckInterval
            commands = refreshLoops(mayPlay: mayPlay)
        }
        guard untilRoll <= 0 else { return commands }
        untilRoll = nextInterval()
        let candidates = sounds.filter { !$0.loops && mayPlay($0) }
        commands.oneShot = candidates.first { unitValue() < $0.entry.chance }?.entry.sound
        return commands
    }

    /// The loops that may play now, against those already asked to play.
    public mutating func refreshLoops(mayPlay: (RegionSound) -> Bool) -> RegionSoundCommands {
        let wanted = sounds.filter { $0.loops && mayPlay($0) }.map(\.entry.sound)
        var commands = RegionSoundCommands()
        commands.fadeLoops = playingLoops.filter { !wanted.contains($0) }
        let anyMayPlay = sounds.contains(where: mayPlay)
        commands.fadeSeconds = anyMayPlay ? Self.loopFadeOutSeconds : Self.emptyListFadeSeconds
        commands.startLoops = wanted.filter { !playingLoops.contains($0) }
        playingLoops = wanted
        return commands
    }

    /// One of `count` files, picked at random; 0 for an empty list.
    public mutating func pick(count: Int) -> Int {
        guard count > 1 else { return 0 }
        return Int(random.next() % UInt64(count))
    }

    private mutating func nextInterval() -> Float {
        let range = Self.rollInterval
        return range.lowerBound + unitValue() * (range.upperBound - range.lowerBound)
    }

    /// A value in [0, 1).
    private mutating func unitValue() -> Float {
        Float(random.next() >> 40) / Float(1 << 24)
    }
}
