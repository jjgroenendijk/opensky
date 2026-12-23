// The script look-away cycle and the path look point.

@testable import OpenSkyActorPresentation
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import simd
import Testing

@MainActor
struct HeadTrackingLookRulesTests {
    @Test func aScriptTargetIsHeldTwentySecondsThenLeftForThree() {
        let settings = HeadTrackingSettings.vanilla
        var timer: Float?
        var away: [Bool] = []
        // One step a second: 20 s on the script target, 3 s away, then again.
        for _ in 0 ..< 47 {
            away.append(HeadTrackingCore.stepScriptTimer(&timer, deltaTime: 1, settings: settings))
        }
        #expect(away[0 ..< 20].allSatisfy { !$0 })
        #expect(!away[20 ..< 23].contains(false))
        // The step that takes the timer below -3 starts it again at 20.
        #expect(away[23 ..< 44].allSatisfy { !$0 })
        #expect(!away[44 ..< 47].contains(false))
    }

    @Test func theScriptTimesComeFromTheGame() throws {
        let store = try GameSettingFixture.store([
            "fAIStayonScriptHeadtrack": .float(2), "fAIRevertToScriptTracking": .float(-1)
        ])
        let settings = HeadTrackingSettings.resolve(store: store)
        var timer: Float?
        let away = (0 ..< 4).map { _ in
            HeadTrackingCore.stepScriptTimer(&timer, deltaTime: 1, settings: settings)
        }
        #expect(away == [false, false, true, false])
    }

    private func distance(
        speed: Float, bodyLength: Float = 0, length: Float = 5000
    ) -> Float? {
        let path = HeadPathAhead(points: [.zero, SIMD3(0, length, 0)])
        return HeadTrackingCore.pathLookPoint(
            path, speed: speed, bodyLength: bodyLength, settings: .vanilla
        )?.y
    }

    /// Two seconds ahead, at least the smallest distance plus the body, 32 for a short one.
    @Test func aWalkerLooksTwoSecondsAheadBetweenTheTwoDistances() {
        #expect(distance(speed: 0) == 160)
        #expect(distance(speed: 0, bodyLength: 200) == 328)
        #expect(distance(speed: 100) == 200)
        #expect(distance(speed: 400) == 512)
        #expect(distance(speed: 400, bodyLength: 600) == 728, "a long body looks past itself")
    }

    @Test func thePathPointFollowsTheCornersOfThePath() throws {
        let corner = HeadPathAhead(
            points: [SIMD3(0, 0, 0), SIMD3(0, 150, 0), SIMD3(300, 150, 0)]
        )
        let point = try #require(HeadTrackingCore.pathLookPoint(
            corner, speed: 100, bodyLength: 0, settings: .vanilla
        ))
        #expect(simd_distance(point, SIMD3(50, 150, 0)) < 0.001)
    }

    @Test func aShortPathGivesItsEndAndAVeryShortOneNothing() {
        #expect(distance(speed: 200, length: 300) == 300)
        #expect(distance(speed: 200, length: 100) == nil)
        #expect(HeadTrackingCore.pathLookPoint(
            HeadPathAhead(points: [.zero]), speed: 0, bodyLength: 0, settings: .vanilla
        ) == nil)
    }
}
