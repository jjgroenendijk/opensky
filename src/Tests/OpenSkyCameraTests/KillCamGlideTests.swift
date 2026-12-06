// The glide between kill-cam shots for each zoom byte, and the run time of a kill cam.

import Foundation
@testable import OpenSkyCamera
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import simd
import Testing

struct KillCamGlideTests {
    private typealias Fixture = ESMFixture

    private static func shot(action: UInt32, maxTime: Float = 2, minTime: Float = 0.5) throws
        -> ResolvedRecord<CameraShot>
    {
        let data = Fixture.u32(action, 0, 2, 0) + Fixture.f32(1, 1, 1, maxTime, minTime, 0)
        let record = try CameraShot(record: Fixture.record("CAMS", fields: [("DATA", data)]))
        return ResolvedRecord(
            id: ResolvedFormID(plugin: "Base.esm", objectID: 0x30), record: record,
            sourcePlugin: "Base.esm"
        )
    }

    private static func glide() -> KillCamGlide {
        KillCamGlide(minimumDistance: 256, defaultSeconds: 1)
    }

    private static let far = SIMD3<Float>(1000, 0, 0)

    /// Zoom byte 0 glides a fly shot in a straight line over 1 s.
    @Test func zeroGlidesInAStraightLine() throws {
        var glide = Self.glide()
        try glide.shotChanged(zoom: 0, shot: Self.shot(action: 1).record.properties, from: .zero)
        #expect(glide.eye(for: Self.far, dt: 0.25) == .zero)
        #expect(glide.eye(for: Self.far, dt: 0.25) == SIMD3(250, 0, 0))
        #expect(glide.isGliding)
        _ = glide.eye(for: Self.far, dt: 0.5)
        #expect(glide.eye(for: Self.far, dt: 0.1) == Self.far)
        #expect(!glide.isGliding)
    }

    @Test func zeroDoesNotGlideAShootShotOrAShortMove() throws {
        var glide = Self.glide()
        try glide.shotChanged(zoom: 0, shot: Self.shot(action: 0).record.properties, from: .zero)
        #expect(glide.eye(for: Self.far, dt: 0.1) == Self.far)
        try glide.shotChanged(zoom: 0, shot: Self.shot(action: 1).record.properties, from: .zero)
        #expect(glide.eye(for: SIMD3(200, 0, 0), dt: 0.1) == SIMD3(200, 0, 0))
    }

    @Test func bit1Cuts() throws {
        var glide = Self.glide()
        try glide.shotChanged(zoom: 1, shot: Self.shot(action: 1).record.properties, from: .zero)
        #expect(glide.eye(for: Self.far, dt: 0.1) == Self.far)
    }

    /// Under 0x02 a zoom shot glides over its min time; the next shot glides again only
    /// while that glide still runs.
    @Test func bit2GlidesAZoomShotOverItsMinTime() throws {
        var glide = Self.glide()
        let zoom = try Self.shot(action: 3, minTime: 0.5).record.properties
        let fly = try Self.shot(action: 1).record.properties
        glide.shotChanged(zoom: 2, shot: zoom, from: .zero)
        _ = glide.eye(for: Self.far, dt: 0.25)
        #expect(glide.eye(for: Self.far, dt: 0) == SIMD3(500, 0, 0))
        glide.shotChanged(zoom: 2, shot: fly, from: SIMD3(500, 0, 0))
        #expect(glide.isGliding)
        _ = glide.eye(for: SIMD3(2000, 0, 0), dt: 0.6)
        #expect(glide.eye(for: SIMD3(2000, 0, 0), dt: 0) == SIMD3(2000, 0, 0))
        glide.shotChanged(zoom: 2, shot: fly, from: SIMD3(2000, 0, 0))
        #expect(!glide.isGliding)
    }

    @Test func theFirstShotNeverGlides() throws {
        var glide = Self.glide()
        try glide.shotChanged(zoom: 0, shot: Self.shot(action: 1).record.properties, from: nil)
        #expect(!glide.isGliding)
    }

    @Test func theRunTimeIsTheSumOfMaxTimesOrTwentySeconds() throws {
        #expect(try KillCamLimits.total(of: [
            Self.shot(action: 0, maxTime: 2),
            Self.shot(action: 1, maxTime: 3)
        ]) == 5)
        #expect(try KillCamLimits.total(of: [Self.shot(action: 0, maxTime: 0)]) == 20)
    }
}
