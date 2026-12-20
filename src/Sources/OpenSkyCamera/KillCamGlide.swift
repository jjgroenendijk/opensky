// How a kill cam moves from one shot to the next, and how long it runs. The rules:
// docs/skyrim/formats/camera-records.md, sections "The zoom byte" and "Shot selection".

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
import simd

/// The glide between two shots: a straight-line move of the eye, with no easing. The
/// rotation is not blended; the new shot's rotation applies from its first frame.
nonisolated public struct KillCamGlide: Equatable, Sendable {
    /// The world clock while a glide runs.
    public static let worldTimeScale: Float = 0.0001
    /// CAMS action 0 shoot and 3 zoom.
    static let shootAction: UInt32 = 0
    static let zoomAction: UInt32 = 3

    /// `fVATSCameraDollyMin`: a glide runs only while the move is longer than this.
    public let minimumDistance: Float
    /// `fVATSCameraDollyTime`.
    public let defaultSeconds: Double
    private(set) var isOn = false
    private(set) var seconds: Double = 0
    private(set) var elapsed: Double = 0
    private(set) var start: SIMD3<Float>?
    public private(set) var isGliding = false

    public init(minimumDistance: Float, defaultSeconds: Double) {
        self.minimumDistance = minimumDistance
        self.defaultSeconds = defaultSeconds
    }

    /// A new shot starts. `eye` is where the camera was, or nil on the first shot. `zoom`
    /// is the chosen path's `DATA` byte.
    public mutating func shotChanged(
        zoom: UInt8,
        shot: CameraShot.Properties?,
        from eye: SIMD3<Float>?
    ) {
        let wasGliding = isGliding
        let action = shot?.action ?? Self.shootAction
        start = eye
        elapsed = 0
        switch zoom & 0x03 {
        case 0:
            isOn = action != Self.shootAction
            seconds = defaultSeconds
            isGliding = isOn
        case 0x02 where action == Self.zoomAction:
            isOn = true
            let minimum = Double(shot?.minTime ?? 0)
            seconds = minimum > 0 ? minimum : defaultSeconds
            isGliding = true
        case 0x02:
            // Another shot keeps the switch and the time, and glides again only when the
            // earlier glide was still running.
            isGliding = isOn && wasGliding
        default:
            isOn = false
            isGliding = false
        }
        isGliding = isGliding && eye != nil
    }

    /// The eye for this frame: `shotEye` once the glide is done, else the point the glide
    /// has reached. Advances the glide by `dt` real seconds.
    public mutating func eye(for shotEye: SIMD3<Float>, dt: Double) -> SIMD3<Float> {
        guard isGliding, let start else { return shotEye }
        let progress = seconds > 0 ? elapsed / seconds : 1
        guard progress < 1, simd_distance(start, shotEye) > minimumDistance else {
            isGliding = false
            return shotEye
        }
        elapsed += max(dt, 0)
        return start + Float(progress) * (shotEye - start)
    }
}

/// How long a kill cam runs.
nonisolated public enum KillCamLimits {
    /// The run time when the shots' max times add up to about 0.
    public static let fallbackSeconds = 20.0
    /// A ranged kill cam while the target still lives, as when the shot misses after all.
    public static let longestWhileAliveSeconds = 6.0
    static let nearZero = 0.0001

    /// The sum of the shots' max times, or 20 s when that is about 0.
    public static func total(of shots: [ResolvedRecord<CameraShot>]) -> Double {
        let sum = shots.reduce(0.0) { $0 + Double($1.record.properties?.maxTime ?? 0) }
        return abs(sum) < nearZero ? fallbackSeconds : sum
    }

    /// Whether a kill cam `elapsed` real seconds old must end.
    public static func ends(
        elapsed: Double, total: Double, isRanged: Bool, targetIsDead: Bool
    ) -> Bool {
        elapsed >= total || (isRanged && !targetIsDead && elapsed >= longestWhileAliveSeconds)
    }
}
