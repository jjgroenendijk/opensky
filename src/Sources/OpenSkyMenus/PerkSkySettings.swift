// The `fStats` game settings that shape the perk sky. `Skyrim.esm` stores four of
// them; the rest default to the game's own values. See docs/skyrim/ui/perk-sky.md.

import Foundation

nonisolated public struct PerkSkySettings: Equatable, Sendable {
    /// `fStatsCameraFOV`, degrees.
    public var cameraFOV: Float = 50
    /// `fStatsStarXIncrement`, `fStatsStarYIncrement`, `fStatsStarZIncrement`: the
    /// offset of one grid step across, one row outward, and the drop per row.
    public var starIncrement: SIMD3<Float> = [5, 15, -9]
    /// `fStatsStarZInitialOffset`: how far row 0 stands above the anchor.
    public var starZInitialOffset: Float = 5
    /// `fStatsStarScale`, and `fStatsLineScale` for a line's width.
    public var starScale: Float = 0.15
    public var lineScale: Float = 0.1175
    /// `fStatsRotationSpeedMax` in seconds per radian, and `fStatsRotationRampTime` in
    /// milliseconds.
    public var rotationSpeedMax: Float = 0.5
    public var rotationRampTime: Float = 2000

    var radiansPerSecond: Float {
        1 / rotationSpeedMax
    }

    var rotationRampSeconds: Float {
        rotationRampTime / 1000
    }

    /// `fStatsSkillsLookAt`, added to the selected anchor in world axes.
    public var skillsLookAt: SIMD3<Float> = [0, 0, 5]
    /// `fStatsStarLookAt`, added to the selected star in world axes, and
    /// `fStatsStarCameraOffset`, added to it in the frame of its tree.
    public var starLookAt: SIMD3<Float> = [0, 0, 1]
    public var starCameraOffset: SIMD3<Float> = [0, -8, 0]

    init() {}

    /// Values from the load order where it has them.
    public init(setting: (String) -> Float?) {
        cameraFOV = setting("fStatsCameraFOV") ?? cameraFOV
        starIncrement = [
            setting("fStatsStarXIncrement") ?? starIncrement.x,
            setting("fStatsStarYIncrement") ?? starIncrement.y,
            setting("fStatsStarZIncrement") ?? starIncrement.z
        ]
        starZInitialOffset = setting("fStatsStarZInitialOffset") ?? starZInitialOffset
        starScale = setting("fStatsStarScale") ?? starScale
        lineScale = setting("fStatsLineScale") ?? lineScale
        rotationSpeedMax = setting("fStatsRotationSpeedMax") ?? rotationSpeedMax
        rotationRampTime = setting("fStatsRotationRampTime") ?? rotationRampTime
        skillsLookAt = Self.vector("fStatsSkillsLookAt", setting) ?? skillsLookAt
        starLookAt = Self.vector("fStatsStarLookAt", setting) ?? starLookAt
        starCameraOffset = Self.vector("fStatsStarCameraOffset", setting) ?? starCameraOffset
    }

    private static func vector(_ name: String, _ setting: (String) -> Float?) -> SIMD3<Float>? {
        guard let x = setting(name + "X"), let y = setting(name + "Y"), let z = setting(name + "Z")
        else { return nil }
        return [x, y, z]
    }
}
