// Which look target wins, the script look-away cycle, and the path look point.

@testable import OpenSkyActorPresentation
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import simd
import Testing

@MainActor
struct HeadTrackingLookRulesTests {
    private static let speaker = ReferenceKey.generated(1)
    private static let marker = ReferenceKey.generated(2)
    private static let passer = ReferenceKey.generated(3)

    @Test func dialogueBeatsAScriptTargetAndAScriptTargetBeatsTheDefault() {
        var targets = HeadLookTargets(
            dialogue: Self.speaker, script: Self.marker, fallback: Self.passer
        )
        #expect(targets.chosen(looksAway: true) == Self.speaker)
        targets.dialogue = nil
        #expect(targets.chosen(looksAway: false) == Self.marker)
        #expect(targets.chosen(looksAway: true) == Self.passer)
        targets.fallback = nil
        #expect(targets.chosen(looksAway: true) == Self.marker, "nothing else to look at")
        targets.script = nil
        #expect(targets.chosen(looksAway: false) == nil)
    }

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
            "fAIStayonScriptHeadtrack": .float(2), "fAIRevertToScriptTracking": .float(-1),
            "fPathLookAtPointTime": .float(1), "fMinPathLookAtPointDist": .float(50),
            "fMaxPathLookAtPointDist": .float(300)
        ])
        let settings = HeadTrackingSettings.resolve(store: store)
        var timer: Float?
        let away = (0 ..< 4).map { _ in
            HeadTrackingCore.stepScriptTimer(&timer, deltaTime: 1, settings: settings)
        }
        #expect(away == [false, false, true, false])
        #expect(HeadTrackingCore.pathLookDistance(speed: 100, settings: settings) == 100)
        #expect(HeadTrackingCore.pathLookDistance(speed: 10, settings: settings) == 50)
        #expect(HeadTrackingCore.pathLookDistance(speed: 900, settings: settings) == 300)
    }

    @Test func aWalkerLooksTwoSecondsAheadBetweenTheTwoDistances() {
        let settings = HeadTrackingSettings.vanilla
        #expect(HeadTrackingCore.pathLookDistance(speed: 0, settings: settings) == 128)
        #expect(HeadTrackingCore.pathLookDistance(speed: 100, settings: settings) == 200)
        #expect(HeadTrackingCore.pathLookDistance(speed: 400, settings: settings) == 512)
    }

    @Test func thePathPointFollowsTheCornersOfThePath() throws {
        let settings = HeadTrackingSettings.vanilla
        let corner = HeadPathAhead(
            speed: 100, points: [SIMD3(0, 0, 0), SIMD3(0, 150, 0), SIMD3(300, 150, 0)]
        )
        let point = try #require(HeadTrackingCore.pathLookPoint(corner, settings: settings))
        #expect(simd_distance(point, SIMD3(50, 150, 0)) < 0.001)
    }

    @Test func aShortPathGivesItsEndAndAVeryShortOneNothing() {
        let settings = HeadTrackingSettings.vanilla
        let short = HeadPathAhead(speed: 200, points: [SIMD3(0, 0, 0), SIMD3(0, 300, 0)])
        #expect(HeadTrackingCore.pathLookPoint(short, settings: settings) == SIMD3(0, 300, 0))
        let ending = HeadPathAhead(speed: 200, points: [SIMD3(0, 0, 0), SIMD3(0, 100, 0)])
        #expect(HeadTrackingCore.pathLookPoint(ending, settings: settings) == nil)
        let still = HeadPathAhead(speed: 0, points: [SIMD3(0, 0, 0)])
        #expect(HeadTrackingCore.pathLookPoint(still, settings: settings) == nil)
    }
}
