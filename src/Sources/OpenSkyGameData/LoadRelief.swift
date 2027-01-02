// Less work per frame while a phone is hot or saves power, in steps. The player's saved
// settings never change. Why each value: docs/opensky/decisions/ios-app.md#heat-and-low-power-mode.

public import Foundation

nonisolated public enum LoadRelief: Int, CaseIterable, Comparable, Sendable {
    case none, light, medium, strong

    public init(heat: ProcessInfo.ThermalState, savesPower: Bool) {
        let step: Self = switch heat {
        case .nominal: .none
        case .fair: .light
        case .serious: .medium
        case .critical: .strong
        @unknown default: .strong
        }
        self = savesPower ? max(step, .light) : step
    }

    public static func < (left: Self, right: Self) -> Bool {
        left.rawValue < right.rawValue
    }

    /// The most frames a second; nil leaves the player's cap.
    private var frameRate: Int? {
        switch self {
        case .none: nil
        case .light, .medium: 30
        case .strong: 20
        }
    }

    private static let lightLimits: [PlayerSettingID: Double] = [
        .shadowDistance: 2000, .renderScale: 3, .rayTracedShadows: 0,
        .screenSpaceReflections: 0, .indirectLight: 0, .ambientOcclusion: 0,
        .depthOfField: 0, .focusShadows: 0, .frameInterpolation: 0
    ]
    private static let mediumLimits: [PlayerSettingID: Double] = [
        .shadowDistance: 1200, .renderScale: 1, .volumetricLight: 0, .shadowLights: 0,
        .waterDepth: 0, .snowSubsurface: 0, .grassFadeStart: 500
    ]

    /// The highest value of each setting. A step also keeps the limits of the steps before it.
    private var limits: [PlayerSettingID: Double] {
        switch self {
        case .none: [:]
        case .light: Self.lightLimits
        case .medium: Self.lightLimits.merging(Self.mediumLimits) { $1 }
        case .strong: Self.medium.limits.merging([.shadowDistance: 600]) { $1 }
        }
    }

    /// The player's settings with the limits on top, as a copy that is never saved.
    @MainActor
    public func settings(from saved: PlayerSettingsStore) -> PlayerSettingsStore {
        var lowered = limits.filter { saved.value($0.key) > $0.value }
        // Option 0 of the render scale is the full size, so it is the highest, not the lowest.
        if let scale = limits[.renderScale], saved.value(.renderScale) == 0 {
            lowered[.renderScale] = scale
        }
        return PlayerSettingsStore(copying: saved, overrides: lowered)
    }

    /// `cap` is frames a second, and 0 is no cap.
    public func frameRateCap(_ cap: Int) -> Int {
        guard let frameRate else { return cap }
        return cap > 0 ? min(cap, frameRate) : frameRate
    }
}
