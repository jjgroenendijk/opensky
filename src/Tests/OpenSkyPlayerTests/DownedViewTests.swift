// The camera on a player that is down: its side, its turns, and the way back
// (docs/skyrim/physics/bleedout.md#the-bleedout-camera).

import Foundation
@testable import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyWorldInterface
import simd
import Testing

struct DownedViewTests {
    private static let focus = SIMD3<Float>(1000, 2000, 50)
    private static let live = FreeFlyCamera(position: SIMD3(1000, 2000, 120), yaw: 0.2, pitch: 0.1)

    private static func down(side: Float = 0, slowsTime: Bool = true) -> DownedView {
        var view = DownedView()
        view.apply(.begin(side: side, slowsTime: slowsTime))
        return view
    }

    private static func picture(
        _ view: inout DownedView, reach: (Float, Bool)
    ) -> FreeFlyCamera? {
        view.picture(live: live, focus: focus) { _ in (distance: reach.0, isFree: reach.1) }
    }

    @Test func itLooksDownAtThePelvisFromTwoHundredUnits() throws {
        var view = Self.down(side: 1)
        let camera = try #require(Self.picture(&view, reach: (200, true)))
        #expect(abs(simd_distance(camera.position, Self.focus) - 200) < 0.01)
        #expect(abs(camera.position.z - Self.focus.z - 100) < 0.01, "30 degrees up")
        let toFocus = simd_normalize(Self.focus - camera.position)
        let ahead = SIMD3(
            cos(camera.yaw) * cos(camera.pitch), sin(camera.yaw) * cos(camera.pitch),
            sin(camera.pitch)
        )
        #expect(simd_distance(toFocus, ahead) < 0.001)
    }

    /// From 10 degrees the tries are 126.6, 243.2, and 359.8 degrees.
    @Test func aBlockedSideTurnsOnByTheOddQuarterTurn() {
        var view = Self.down(side: 10 * .pi / 180)
        var tried: [Float] = []
        _ = view.picture(live: Self.live, focus: Self.focus) { offset in
            let degrees = atan2(offset.y, offset.x) * 180 / .pi
            tried.append(degrees < 0 ? degrees + 360 : degrees)
            return (tried.count == 4 ? 60 : 10, false)
        }
        #expect(tried.count == 4)
        for (angle, wanted) in zip(tried, [10, 126.62, 243.24, 359.86] as [Float]) {
            #expect(abs(angle - wanted) < 0.1)
        }
    }

    @Test func withEverySideBlockedItMovesInOnTheLast() throws {
        var view = Self.down()
        let camera = try #require(Self.picture(&view, reach: (60, false)))
        #expect(abs(simd_distance(camera.position, Self.focus) - 60) < 0.01)
    }

    @Test func aFreeSideIsKept() {
        var view = Self.down(side: 2)
        _ = view.picture(live: Self.live, focus: Self.focus) { _ in (200, true) }
        #expect(view.phase == .down(side: 2, slowsTime: true))
    }

    @Test func itGoesBackInHalfASecond() throws {
        var view = Self.down()
        let start = try #require(Self.picture(&view, reach: (200, true)))
        view.apply(.end)
        #expect(!view.isDown)
        view.advance(by: 0.25)
        let half = try #require(Self.picture(&view, reach: (200, true)))
        #expect(simd_distance(half.position, (start.position + Self.live.position) / 2) < 0.01)
        view.advance(by: 0.25)
        let after = Self.picture(&view, reach: (200, true))
        #expect(after == nil)
    }

    @Test func aPoseGivesItsCameraBack() {
        var camera = Self.live
        camera.roll = 0.3
        let back = FreeFlyCameraPose(camera).camera
        #expect(abs(back.yaw - camera.yaw) < 0.001)
        #expect(abs(back.pitch - camera.pitch) < 0.001)
        #expect(abs(back.roll - camera.roll) < 0.001)
    }

    @Test func onlyABleedoutSlowsTime() {
        #expect(DownedView().timeScale == 1)
        #expect(Self.down().timeScale == 0.8)
        #expect(Self.down(slowsTime: false).timeScale == 1)
        var view = Self.down()
        view.apply(.drop)
        #expect(view.phase == .off)
        #expect(view.timeScale == 1)
        view.apply(.end)
        #expect(view.phase == .off, "nothing to go back from")
    }
}
