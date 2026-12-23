// Region sounds: at each check the list is walked in order, the loops that may play are kept
// playing, the one-shots roll, and at most one new sound starts.
// See docs/skyrim/audio/world-sfx.md#region-sounds.

import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// One region sound with what its SNDR says about it.
nonisolated public struct RegionSound: Equatable, Sendable {
    public let entry: AmbienceBed.Entry
    /// The `SNDR` CTDA conditions, run on the player.
    public let conditions: [Condition]

    public init(entry: AmbienceBed.Entry, conditions: [Condition] = []) {
        self.entry = entry
        self.conditions = conditions
    }

    /// The chance decides it, not the `SNDR` `LNAM`.
    public var loops: Bool {
        entry.chance >= 1
    }
}

/// What the director does next, by sound FormID.
nonisolated public struct RegionSoundCommands: Equatable, Sendable {
    /// Loops that may no longer play, faded out over `fadeSeconds`.
    public var fadeLoops: [FormID] = []
    public var fadeSeconds: Float = 0
    public var startLoop: FormID?
    public var oneShot: FormID?

    public init() {}
}

nonisolated public struct RegionSoundScheduler: Equatable, Sendable {
    /// A check runs when more than this has passed since the last one.
    public static let checkInterval: Float = 0.5
    /// A one-shot starts when its roll is at most its chance times this.
    static let chanceScale: Float = 0.5
    /// A loop that may no longer play fades out over this long, while others may play.
    public static let loopFadeOutSeconds: Float = 8
    /// When no sound may play any more, the loops fade out over this long.
    public static let emptyListFadeSeconds: Float = 0.3
    /// A region loop fades in over this long.
    public static let loopFadeInSeconds: Float = 6

    public private(set) var sounds: [RegionSound] = []
    /// The loops asked to play, in the order they started.
    public private(set) var playingLoops: [FormID] = []
    private var random: SplitMix64
    /// Infinite before the first check.
    private var sinceCheck = Float.infinity

    public init(seed: UInt64 = SplitMix64.increment) {
        random = SplitMix64(seed: seed)
    }

    /// The next check fades the loops the new list lacks and keeps those it shares.
    public mutating func replace(_ sounds: [RegionSound]) {
        self.sounds = sounds
    }

    /// Forgets every loop, as turning ambience off does. The list stays wanted, and the next
    /// step checks it.
    public mutating func stopAll() {
        playingLoops = []
        sinceCheck = .infinity
    }

    public mutating func advance(
        deltaTime: Float,
        mayPlay: (RegionSound) -> Bool
    ) -> RegionSoundCommands {
        sinceCheck += max(0, deltaTime)
        guard sinceCheck > Self.checkInterval else { return RegionSoundCommands() }
        sinceCheck = 0
        let allowed = sounds.filter(mayPlay)
        var commands = RegionSoundCommands()
        let wanted = Set(allowed.filter(\.loops).map(\.entry.sound))
        commands.fadeLoops = playingLoops.filter { !wanted.contains($0) }
        commands.fadeSeconds = allowed.isEmpty ? Self.emptyListFadeSeconds
            : Self.loopFadeOutSeconds
        playingLoops.removeAll { !wanted.contains($0) }
        guard let start = allowed.first(where: { starts($0) }) else { return commands }
        if start.loops {
            playingLoops.append(start.entry.sound)
            commands.startLoop = start.entry.sound
        } else {
            commands.oneShot = start.entry.sound
        }
        return commands
    }

    private mutating func starts(_ sound: RegionSound) -> Bool {
        guard sound.loops else { return unitValue() <= sound.entry.chance * Self.chanceScale }
        return !playingLoops.contains(sound.entry.sound)
    }

    /// Where a one-shot plays around the listener.
    public mutating func place(around listener: SIMD3<Float>) -> SIMD3<Float> {
        let side = (100 + unitValue() * 550) * sign()
        return listener + SIMD3(side, 100 * sign(), 256)
    }

    /// One of `count` files, picked at random; 0 for an empty list.
    public mutating func pick(count: Int) -> Int {
        guard count > 1 else { return 0 }
        return Int(random.next() % UInt64(count))
    }

    private mutating func sign() -> Float {
        unitValue() < 0.5 ? -1 : 1
    }

    /// A value in [0, 1).
    private mutating func unitValue() -> Float {
        Float(random.next() >> 40) / Float(1 << 24)
    }
}
