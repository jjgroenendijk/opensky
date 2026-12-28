// The Toggle POV tap and hold rule and the wheel zoom, with synthetic frames. No game assets.

@testable import OpenSkyPlayer
import Testing

struct PointOfViewToggleTests {
    private static let dt: Float = 1 / 60

    private func frames(
        _ toggle: inout PointOfViewToggle, _ count: Int, in view: PointOfViewToggle.View,
        look: SIMD2<Float> = .zero, still: Bool = true
    ) -> [PointOfViewToggle.Change] {
        (0 ..< count).map { _ in
            toggle.advance(in: view, look: look, standingStill: still, dt: Self.dt).change
        }
    }

    @Test func aTapInFirstPersonGlidesOutToTheSavedZoom() {
        var toggle = PointOfViewToggle(targetZoom: 0.5, savedZoom: 0.5)
        toggle.press(in: .firstPerson)
        #expect(!frames(&toggle, 6, in: .firstPerson).contains(.toThirdPerson))
        #expect(toggle.release(in: .firstPerson) == .toThirdPerson)
        #expect(toggle.zoom == PointOfViewToggle.closestZoom)
        #expect(toggle.targetZoom == 0.5)
        _ = frames(&toggle, 60, in: .thirdPerson)
        #expect(abs(toggle.zoom - 0.5) < 1e-4, "0.7 of zoom at 0.8 a second takes 0.875 s")
    }

    @Test func aHoldInFirstPersonSwitchesAtOnceAtTheClosestZoom() throws {
        var toggle = PointOfViewToggle(targetZoom: 0.5, savedZoom: 0.5)
        toggle.press(in: .firstPerson)
        let changes = frames(&toggle, 20, in: .firstPerson)
        let first = try #require(changes.firstIndex(of: .toThirdPerson))
        #expect((14 ... 15).contains(first), "0.25 s is the 15th frame")
        #expect(toggle.release(in: .firstPerson) == .none)
        _ = frames(&toggle, 30, in: .thirdPerson)
        #expect(toggle.zoom == PointOfViewToggle.closestZoom)
    }

    @Test func aTapInThirdPersonGlidesInThenSwitches() throws {
        var toggle = PointOfViewToggle(targetZoom: 0.2, savedZoom: 0.2)
        toggle.press(in: .thirdPerson)
        _ = frames(&toggle, 3, in: .thirdPerson)
        #expect(toggle.release(in: .thirdPerson) == .none)
        #expect(toggle.isGoingToFirstPerson)
        let changes = frames(&toggle, 40, in: .thirdPerson)
        // 0.4 of zoom at 0.8 a second is 0.5 s, so 30 frames.
        let first = try #require(changes.firstIndex(of: .toFirstPerson))
        #expect((29 ... 30).contains(first))
        #expect(toggle.savedZoom == 0.2)
    }

    @Test func aHoldThatZoomsStaysInThirdPerson() {
        var toggle = PointOfViewToggle(targetZoom: 0.2, savedZoom: 0.2)
        toggle.press(in: .thirdPerson)
        let orbit = toggle.advance(
            in: .thirdPerson,
            look: [0.5, 2],
            standingStill: true,
            dt: Self.dt
        )
        #expect(abs(toggle.targetZoom - 0.3) < 1e-5)
        #expect(abs(orbit.orbit - 3 * 0.5 * Self.dt) < 1e-6)
        #expect(toggle.release(in: .thirdPerson) == .none)
        #expect(!toggle.isGoingToFirstPerson)
    }

    @Test func aHoldWhileMovingDoesNotZoom() {
        var toggle = PointOfViewToggle(targetZoom: 0.2, savedZoom: 0.2)
        toggle.press(in: .thirdPerson)
        _ = toggle.advance(in: .thirdPerson, look: [0, 2], standingStill: false, dt: Self.dt)
        #expect(toggle.targetZoom == 0.2)
        #expect(toggle.release(in: .thirdPerson) == .none)
        #expect(toggle.isGoingToFirstPerson)
    }

    @Test func theWheelZoomsAndSwitchesAtTheEnds() {
        var toggle = PointOfViewToggle()
        #expect(toggle.wheel(steps: 1, in: .firstPerson) == .none)
        #expect(toggle.wheel(steps: -1, in: .firstPerson) == .toThirdPerson)
        #expect(toggle.zoom == PointOfViewToggle.closestZoom)
        #expect(toggle.wheel(steps: -2, in: .thirdPerson) == .none)
        #expect(abs(toggle.targetZoom - -0.05) < 1e-5)
        #expect(toggle.wheel(steps: 2, in: .thirdPerson) == .none)
        #expect(toggle.wheel(steps: 1, in: .thirdPerson) == .toFirstPerson)
        #expect(toggle.wheel(steps: -100, in: .thirdPerson) == .none)
        #expect(toggle.targetZoom == PointOfViewToggle.farthestZoom)
    }

    /// The first tap of a new game glides out to 0. A load shows the saved target at once.
    @Test func aNewGameStartsAtZoomZeroAndALoadAtItsOwn() {
        var toggle = PointOfViewToggle()
        #expect(PointOfViewToggle.distance(zoom: toggle.zoom) == 155)
        toggle.press(in: .firstPerson)
        #expect(toggle.release(in: .firstPerson) == .toThirdPerson)
        #expect(toggle.zoom == PointOfViewToggle.closestZoom && toggle.targetZoom == 0)
        let loaded = PointOfViewToggle(targetZoom: 0.4, savedZoom: 5)
        #expect(loaded.zoom == 0.4 && loaded.targetZoom == 0.4)
        #expect(loaded.savedZoom == PointOfViewToggle.farthestZoom)
    }

    @Test func theZoomGivesTheGamesDistances() {
        #expect(abs(PointOfViewToggle.distance(zoom: -0.2) - 66) < 1e-3)
        #expect(PointOfViewToggle.distance(zoom: 1) == 600)
        #expect(PointOfViewToggle.distance(zoom: 0, onFlyingMount: true) == 1200)
        #expect(PointOfViewToggle.distance(zoom: 1, onFlyingMount: true) == 2400)
        #expect(abs(PointOfViewToggle.distance(zoom: -0.2, onFlyingMount: true) - 960) < 1e-3)
    }

    /// A mount takes the key's release, so the key counts as up and nothing switches.
    @Test func aKeyLetGoOnAMountSwitchesNothing() {
        var toggle = PointOfViewToggle(targetZoom: 0.5, savedZoom: 0.5)
        toggle.press(in: .firstPerson)
        toggle.letGo()
        #expect(!frames(&toggle, 20, in: .firstPerson).contains(.toThirdPerson))
        #expect(toggle.release(in: .firstPerson) == .none)
    }
}
