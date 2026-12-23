// The INI section `[HeadTracking]`. A plugin's game setting with one of these names
// changes nothing (docs/skyrim/animation/head-tracking.md#where-the-settings-are).

nonisolated public struct HeadTrackingINI: Equatable, Sendable {
    /// `bDisableHeadTracking`: every actor ignores its look targets. A walking actor
    /// still looks along its path.
    public var isDisabled = false
    /// `iUpdateActorsPerFrame`: how many actors look for a default target in one frame.
    public var checksPerFrame = 10
    /// `fUpdateDelaySecondsMin` and `...Max`: how often one actor looks for a target.
    public var checkMinimum: Float = 1
    public var checkMaximum: Float = 1.5
    /// `fPathLookAtPointTime`: the look point is where the actor will be after this time.
    public var pathLookSeconds: Float = 2
    /// `fMinPathLookAtPointDist` and `fMaxPathLookAtPointDist`, in game units.
    public var pathLookMinimum: Float = 128
    public var pathLookMaximum: Float = 512

    public init() {}

    /// The settings from the game's INI files; a missing value keeps its default.
    public init(ini: INISettings) {
        self.init()
        func read(_ key: String, _ value: inout Float) {
            guard
                let found = ini.float(section: "HeadTracking", key: key)?.value, found >= 0
            else { return }
            value = found
        }
        var disabled: Float = 0
        read("bDisableHeadTracking", &disabled)
        isDisabled = disabled != 0
        var checks = Float(checksPerFrame)
        read("iUpdateActorsPerFrame", &checks)
        checksPerFrame = Int(min(checks, Float(Int32.max)))
        read("fUpdateDelaySecondsMin", &checkMinimum)
        read("fUpdateDelaySecondsMax", &checkMaximum)
        checkMaximum = max(checkMinimum, checkMaximum)
        read("fPathLookAtPointTime", &pathLookSeconds)
        read("fMinPathLookAtPointDist", &pathLookMinimum)
        read("fMaxPathLookAtPointDist", &pathLookMaximum)
    }
}
