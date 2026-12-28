// The rider's view: which way it looks at the start, what the mount's turn does to it, its own
// zoom, and the way back to the old view.

@testable import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyWorldInterface
import simd
import Testing

struct RideViewTests {
    private static func riding(_ kind: MountKind = .horse, heading: Float = 0) -> RideView {
        var view = RideView()
        view.begin(on: kind, heading: heading, from: .walk)
        return view
    }

    private static func camera(_ position: SIMD3<Float>, yaw: Float = 0) -> FreeFlyCamera {
        FreeFlyCamera(position: position, yaw: yaw, pitch: 0)
    }

    @Test func aMovingHorseLeavesTheViewUntilNinetyDegrees() {
        var view = Self.riding()
        #expect(abs(view.turn(yaw: 1, heading: 0.5, speed: 300) - 1) < 1e-5)
        let dragged = view.turn(yaw: 1, heading: -1.5, speed: 300)
        #expect(abs(dragged - (.pi / 2 - 1.5)) < 1e-5)
    }

    /// The first moving frame takes the turn of the standing horse off again.
    @Test func aStandingHorseTurnsTheViewAlong() {
        var view = Self.riding()
        let turned = view.turn(yaw: 2.5, heading: 0.2, speed: 0)
        #expect(abs(turned - 2.7) < 1e-5, "it may look all around")
        var other = Self.riding()
        let along = other.turn(yaw: 1, heading: 0.2, speed: 0)
        #expect(abs(along - 1.2) < 1e-5)
        #expect(abs(other.turn(yaw: along, heading: 0.2, speed: 10) - 1) < 1e-5)
    }

    @Test func aDragonAlwaysTurnsTheViewAlong() {
        var view = Self.riding(.dragon)
        #expect(abs(view.turn(yaw: 2.5, heading: 0.3, speed: 900) - 2.8) < 1e-5)
    }

    @Test func eachMountKeepsItsZoomForTheNextRide() {
        var view = Self.riding()
        #expect(view.zoom?.targetZoom == 0)
        view.zoom = PointOfViewToggle(targetZoom: 0.5)
        view.end(in: .thirdPerson)
        #expect(view.zoom == nil)
        view.begin(on: .dragon, heading: 0, from: .walk)
        #expect(view.zoom?.targetZoom == 0)
        view.begin(on: .horse, heading: 0, from: .walk)
        #expect(view.zoom?.targetZoom == 0.5)
    }

    @Test func theOldViewComesBackInHalfASecond() throws {
        var view = Self.riding()
        view.note(picture: Self.camera(.zero, yaw: 3))
        view.end(in: .thirdPerson)
        #expect(view.isBlending)
        #expect(view.advance(dt: 0.25) == nil)
        let live = Self.camera(SIMD3(500, 0, 0), yaw: -3)
        let picture = try #require(view.picture(live: live, eye: SIMD3(100, 0, 0)))
        #expect(abs(picture.position.x - 50) < 1e-3, "first person aims at the eye")
        #expect(abs(abs(picture.yaw) - .pi) < 1e-3, "it turns the short way")
        #expect(view.advance(dt: 0.25) == .walk)
        #expect(!view.isBlending)
        #expect(view.picture(live: live, eye: .zero) == nil)
    }

    @Test func aFallOrAForcedViewEndsWithoutABlend() {
        var fallen = Self.riding()
        fallen.note(picture: Self.camera(.zero))
        fallen.forget()
        fallen.end(in: .thirdPerson)
        #expect(!fallen.isBlending)

        var forced = Self.riding(.dragon)
        forced.note(picture: Self.camera(.zero))
        forced.end(in: .walk)
        #expect(!forced.isBlending, "a script already chose first person")
    }
}
