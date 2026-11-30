// The landing clip choice: the first candidate whose way stays above the stored maximum
// heights, or else the last.

@testable import OpenSkyWorldInterface
import simd
import Testing

struct DragonLandingClearanceTests {
    private static let perch = SIMD3<Float>(16643, -81299, 9143)
    private static let straight = DragonLandingClip(
        event: "FlyStopPerchTower", travel: SIMD3(0, 2048, -2048), seconds: 1.333
    )
    private static let vertical = DragonLandingClip(
        event: "FlyStopPerchTowerVertical", travel: SIMD3(0, 0, -2048), seconds: 1.333
    )
    private static let hastyVertical = DragonLandingClip(
        event: "FlyStopHastyVertical", travel: SIMD3(0, 0, -2048), seconds: 1.333
    )

    /// A tower roof at 9,728 within 700 units of the perch; ground at 8,300 elsewhere.
    private static func helgen(_ point: SIMD2<Float>) -> Float? {
        simd_distance(point, SIMD2(perch.x, perch.y)) < 700 ? 9728 : 8300
    }

    private static func clearance(
        radius: Float = 400, _ maxHeight: @escaping (SIMD2<Float>) -> Float?
    ) -> DragonLandingClearance {
        DragonLandingClearance(radius: radius, maxHeight: maxHeight)
    }

    @Test func theTowerRoofBlocksEveryTestedClipSoTheLastComesDown() {
        let chosen = Self.clearance(Self.helgen).landing(
            [Self.straight, Self.vertical, Self.straight, Self.hastyVertical],
            at: Self.perch, yaw: 4.72
        )
        #expect(chosen == Self.hastyVertical)
    }

    @Test func openGroundKeepsTheFirstClip() {
        let chosen = Self.clearance { _ in 8300 }.landing(
            [Self.straight, Self.hastyVertical], at: Self.perch, yaw: 4.72
        )
        #expect(chosen == Self.straight)
    }

    /// Without stored heights, as in an interior, every point passes.
    @Test func noStoredHeightsKeepsTheFirstClip() {
        let open = Self.clearance { _ in nil }
        #expect(open.landing([Self.vertical, Self.hastyVertical], at: Self.perch, yaw: 0)
            == Self.vertical)
        #expect(open.landing([], at: Self.perch, yaw: 0) == nil)
    }

    /// The vertical end point is two radii above the landing point; an unknown radius is 35.
    @Test func theLastStretchAboveTheLandingPointIsNotTested() {
        let roof: (SIMD2<Float>) -> Float? = { _ in Self.perch.z + 10 }
        #expect(Self.clearance(roof).isClearLanding(Self.vertical, at: Self.perch, yaw: 0))
        #expect(Self.clearance(radius: 0, roof).radius == DragonLandingClearance.defaultRadius)
        #expect(Self.clearance(radius: 0, roof).isClearLanding(
            Self.vertical,
            at: Self.perch,
            yaw: 0
        ))
        #expect(!Self.clearance { _ in Self.perch.z + 500 }
            .isClearLanding(Self.vertical, at: Self.perch, yaw: 0))
    }

    @Test func theSampledSquareGrowsWithTheRadius() {
        var samples = 0
        _ = Self.clearance(radius: 129) { _ in
            samples += 1
            return nil
        }.highest(around: Self.perch)
        #expect(samples == 25)
    }

    private static let takeOff = DragonLandingClip(
        event: "TakeOff", travel: SIMD3(0, 2048, 1024), seconds: 2
    )
    private static let takeOffVertical = DragonLandingClip(
        event: "TakeOff_Vertical", travel: SIMD3(0, 0, 2048), seconds: 2
    )

    /// A cliff ahead blocks the forward take-off, so the dragon leaves straight up.
    @Test func aBlockedWayAheadTakesOffStraightUp() {
        let ground = SIMD3<Float>(0, 0, 0)
        let cliff = Self.clearance { $0.x > 600 ? 3000 : 0 }
        #expect(cliff.takeOff(
            [Self.takeOff, Self.takeOffVertical], from: ground, yaw: 0, hoverStop: false
        ) == Self.takeOffVertical)
        #expect(Self.clearance { _ in 0 }.takeOff(
            [Self.takeOff, Self.takeOffVertical], from: ground, yaw: 0, hoverStop: false
        ) == Self.takeOff)
    }

    /// A hover stop cuts back one radius only, so a roof just above the start blocks it.
    @Test func aHoverStopTestsCloserToItsStart() {
        let start = SIMD3<Float>(0, 0, 1000)
        let roof = Self.clearance(radius: 100) { _ in 1050 }
        let hoverStop = DragonLandingClip(event: "HoverStop", travel: SIMD3(0, 0, 300), seconds: 1)
        let still = DragonLandingClip(event: "HoverStopVertical", travel: .zero, seconds: 1)
        #expect(roof.takeOff([hoverStop, still], from: start, yaw: 0, hoverStop: true) == still)
        #expect(roof.takeOff([still, hoverStop], from: start, yaw: 0, hoverStop: false) == still)
    }
}
