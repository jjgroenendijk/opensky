// Where a projectile's flight sound plays each frame (docs/skyrim/formats/projectiles.md).

import OpenSkyAudio
import OpenSkyFormatsESM
import simd
import Testing

struct ProjectileFlyByTests {
    private static func source(at position: SIMD3<Float>, byPlayer: Bool) -> ProjectileSoundSource {
        ProjectileSoundSource(
            id: 1, sound: FormID(0xB), position: position, firedByPlayer: byPlayer, isArrow: true
        )
    }

    /// The nearest point lies on the line through the frame's flight, not clamped to it.
    @Test func theNearestPointLiesOnTheUnclampedFlightLine() {
        let from = SIMD3<Float>(10, 0, 0)
        let to = SIMD3<Float>(90, 0, 0)
        #expect(ProjectileFlyBy.point(from: from, to: to, listener: SIMD3(50, 30, 0)) == SIMD3(
            50,
            0,
            0
        ))
        #expect(ProjectileFlyBy.point(from: from, to: to, listener: SIMD3(500, 9, 0)) == SIMD3(
            500,
            0,
            0
        ))
        #expect(ProjectileFlyBy.point(from: from, to: to, listener: SIMD3(-40, 9, 0)) == SIMD3(
            -40,
            0,
            0
        ))
        #expect(ProjectileFlyBy.point(from: to, to: to, listener: .zero) == to)
    }

    /// An arrow that passes the listener plays at its nearest point while in range; with no
    /// output model it never does, and with one that does not attenuate it always does.
    @Test func aPassingProjectilePlaysAtItsNearestPointWhileInRange() {
        let passed = Self.source(at: SIMD3(90, 0, 0), byPlayer: false)
        let listener = SIMD3<Float>(50, 30, 0)
        func flyBy(_ range: ProjectileFlyByRange) -> SIMD3<Float>? {
            ProjectileFlyBy.position(
                of: passed, previous: SIMD3(10, 0, 0), listener: listener, range: range
            )
        }
        #expect(flyBy(.within(50)) == SIMD3(50, 0, 0))
        #expect(flyBy(.within(30)) == nil)
        #expect(flyBy(.never) == nil)
        #expect(flyBy(.always) == SIMD3(50, 0, 0))
    }

    /// The range comes from the output model: none, one without attenuation, or its maximum.
    @Test func theRangeFollowsTheOutputModel() {
        #expect(ProjectileFlyByRange(outputModel: nil) == .never)
        let flat = OutputModelProfile(routing: .positional, attenuation: nil, reverbSend: 0)
        #expect(ProjectileFlyByRange(outputModel: flat) == .always)
        let curve = AttenuationCurve(minimumDistance: 70, maximumDistance: 4000, points: [])
        let fading = OutputModelProfile(routing: .positional, attenuation: curve, reverbSend: 0)
        #expect(ProjectileFlyByRange(outputModel: fading) == .within(4000))
    }

    /// The player's own shot and a first frame play where the projectile is.
    @Test func thePlayersShotAndAFirstFrameFollowTheProjectile() {
        let own = Self.source(at: SIMD3(100, 0, 0), byPlayer: true)
        #expect(ProjectileFlyBy.position(
            of: own, previous: SIMD3(-100, 0, 0), listener: SIMD3(0, 20, 0), range: .always
        ) == nil)
        let first = Self.source(at: SIMD3(100, 0, 0), byPlayer: false)
        #expect(ProjectileFlyBy.position(
            of: first, previous: nil, listener: SIMD3(0, 20, 0), range: .always
        ) == nil)
    }
}
