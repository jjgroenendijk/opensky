// The settings behind head tracking. Those of the INI section `[HeadTracking]` and the
// game settings are separate lists (docs/skyrim/animation/head-tracking.md).

import Foundation
public import OpenSkyGameData

/// When an actor glances away from what it looks at, and how far. Seconds and degrees.
nonisolated public struct HeadGlanceTiming: Equatable, Sendable {
    /// The smallest and largest glance, in degrees on each axis.
    public var offsetMin: Float
    public var offsetMax: Float
    /// Seconds into each cycle when the glance starts.
    public var pickNewOffset: Float
    /// Seconds one cycle lasts; the look is back on the target at its start.
    public var resetPosition: Float
    public var stayInOffsetMin: Float
    public var stayInOffsetMax: Float

    public init(
        offsetMin: Float, offsetMax: Float, pickNewOffset: Float, resetPosition: Float,
        stayInOffsetMin: Float, stayInOffsetMax: Float
    ) {
        self.offsetMin = offsetMin
        self.offsetMax = offsetMax
        self.pickNewOffset = pickNewOffset
        self.resetPosition = resetPosition
        self.stayInOffsetMin = stayInOffsetMin
        self.stayInOffsetMax = stayInOffsetMax
    }
}

nonisolated public struct HeadTrackingSettings: Equatable, Sendable {
    public var ini = HeadTrackingINI()
    /// `fAIStayonScriptHeadtrack`: seconds an actor looks at its script target before it
    /// looks away at its default target.
    public var stayOnScript: Float = 20
    /// `fAIRevertToScriptTracking`: the look-away ends when the script timer falls below
    /// this, so its size is the seconds the look-away lasts.
    public var revertToScript: Float = -3
    /// `fAIHoldDefaultHeadTrackTimer`: seconds a cleared target stays the default target.
    public var holdDefault: Float = 5
    /// `fAIHeadTrack...`.
    public var idle = HeadGlanceTiming(
        offsetMin: 0, offsetMax: 0, pickNewOffset: 2, resetPosition: 4,
        stayInOffsetMin: 1, stayInOffsetMax: 2
    )
    /// `fAIHeadTrackDialogue...`; the one offset value is both the smallest and the largest.
    public var dialogue = HeadGlanceTiming(
        offsetMin: 0, offsetMax: 0, pickNewOffset: 2, resetPosition: 4,
        stayInOffsetMin: 1, stayInOffsetMax: 2
    )

    public static let vanilla = Self()

    public init() {}

    public static func resolve(
        store: GameSettingStore, ini: HeadTrackingINI = HeadTrackingINI()
    ) -> Self {
        var settings = vanilla
        settings.ini = ini
        store.read("fAIHoldDefaultHeadTrackTimer", into: &settings, \.holdDefault)
        store.read("fAIStayonScriptHeadtrack", into: &settings, \.stayOnScript)
        store.read("fAIRevertToScriptTracking", into: &settings, \.revertToScript)
        readGlance("fAIHeadTrack", into: &settings, \.idle, store: store)
        readGlance("fAIHeadTrackDialogue", into: &settings, \.dialogue, store: store)
        return settings
    }

    private static func readGlance(
        _ prefix: String, into settings: inout Self,
        _ keyPath: WritableKeyPath<Self, HeadGlanceTiming>, store: GameSettingStore
    ) {
        var timing = settings[keyPath: keyPath]
        if let value = store.number("\(prefix)OffsetRandomValue") {
            timing.offsetMin = value
            timing.offsetMax = value
        }
        store.read("\(prefix)OffsetRandomValueMin", into: &timing, \.offsetMin)
        store.read("\(prefix)OffsetRandomValueMax", into: &timing, \.offsetMax)
        store.read("\(prefix)PickNewOffsetTimer", into: &timing, \.pickNewOffset)
        store.read("\(prefix)ResetPositionTimer", into: &timing, \.resetPosition)
        store.read("\(prefix)StayInOffsetMin", into: &timing, \.stayInOffsetMin)
        store.read("\(prefix)StayInOffsetMax", into: &timing, \.stayInOffsetMax)
        settings[keyPath: keyPath] = timing
    }
}
