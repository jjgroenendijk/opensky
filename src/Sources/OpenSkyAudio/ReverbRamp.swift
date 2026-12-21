// The reverb change: the wet level reaches the acoustic space's level in one fixed time.
// The node holds one preset, so a change of room fades the old room out in the first half
// of that time and the new one in over the second. See docs/skyrim/formats/acoustic-space.md.

import Foundation
import simd

nonisolated public struct ReverbRamp: Equatable, Sendable {
    /// Seconds a whole change takes, whatever the levels.
    static let duration: Float = 0.5

    public private(set) var target = ReverbSetting.off
    /// The preset the node has loaded, nil while off.
    public private(set) var room: ReverbRoom?
    /// The current wet level in dB.
    private(set) var level = ReverbSetting.levelRange.lowerBound
    /// The wet level the current change started from.
    private var startLevel = ReverbSetting.levelRange.lowerBound
    private var elapsed = ReverbRamp.duration
    private var swapsRoom = false
    /// A fixed wet level in dB for listening tests; nil follows the ramp.
    var wetOverride: Float?
    /// The preset last loaded into the node, so a ramp step does not reload it.
    var loadedRoom: ReverbRoom?

    public init() {}

    var appliedLevel: Float {
        wetOverride.map { min(max($0, ReverbSetting.levelRange.lowerBound), 40) } ?? level
    }

    /// Starts a change toward `setting`; the setting it already heads for restarts nothing.
    public mutating func setTarget(_ setting: ReverbSetting) {
        guard setting != target else { return }
        target = setting
        startLevel = level
        elapsed = 0
        if room == nil || (!setting.isOff && level <= ReverbSetting.levelRange.lowerBound) {
            room = setting.room
        }
        swapsRoom = !setting.isOff && room != setting.room
    }

    /// Moves the level one step. Returns true when the level or room changed.
    @discardableResult
    mutating func advance(_ seconds: Float) -> Bool {
        guard elapsed < Self.duration else { return false }
        elapsed = min(elapsed + (seconds.isFinite ? max(seconds, 0) : 0), Self.duration)
        let before = (room, level)
        let progress = elapsed / Self.duration
        let floor = ReverbSetting.levelRange.lowerBound
        if !swapsRoom {
            level = simd_mix(startLevel, target.isOff ? floor : target.level, progress)
        } else if progress < 0.5 {
            level = simd_mix(startLevel, floor, progress * 2)
        } else {
            room = target.room
            level = simd_mix(floor, target.level, progress * 2 - 1)
        }
        if target.isOff, progress >= 1 {
            room = nil
        }
        return before.0 != room || before.1 != level
    }
}
