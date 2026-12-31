// The small random eye movements: the roll each expression gives, and the steps toward it
// (docs/skyrim/actors/face-morphs.md#eye-movement).

@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyGameData
import OpenSkyWorldInterface
import Testing

struct EyeDriftTests {
    private static let settings = FaceAnimationSettings.vanilla

    /// Gives `values` in order, then the last one again.
    private static func numbers(_ values: [Float]) -> () -> Float {
        var left = values
        return { left.count > 1 ? left.removeFirst() : left.first ?? 0 }
    }

    @Test func theStrongestExpressionWinsAndTheFirstWinsATie() {
        #expect(EyeDrift.strongest(of: [:]) == nil)
        #expect(EyeDrift.strongest(of: ["MoodSad": 0.2, "MoodHappy": 0.6]) == "MoodHappy")
        #expect(EyeDrift.strongest(of: ["MoodSad": 0.5, "MoodHappy": 0.5]) == "MoodHappy")
    }

    @Test(arguments: [
        (nil, "Angry"), ("MoodAnger", "Angry"), ("MoodNeutral", "Neutral"),
        ("DialogueSurprise", "Happy"), ("DialogueSad", "Sad"), ("MoodFear", "Fear"),
        ("CombatAnger", nil), ("MoodPuzzled", nil)
    ] as [(String?, String?)])
    func eachExpressionHasItsRange(expression: String?, range: String?) {
        #expect(EyeDrift.roll(for: expression)?.range == range)
    }

    @Test func aRollLooksStraightOrAside() {
        var eyes = EyeDrift()
        eyes.advance(
            0, showing: ["MoodNeutral": 1], settings: Self.settings,
            random: Self.numbers([0.29, 0.5])
        )
        #expect(eyes.offset == .forward)
        #expect(eyes.timer == 3.5)
        eyes = EyeDrift()
        eyes.advance(
            0, showing: ["MoodNeutral": 1], settings: Self.settings,
            random: Self.numbers([0.3, 1, 1, 0])
        )
        #expect(eyes.offset != .forward)
        #expect(eyes.timer == 0.5)
    }

    @Test func fearTurnsTheEyesOnlySideways() {
        var eyes = EyeDrift()
        eyes.advance(
            0, showing: ["MoodFear": 1], settings: Self.settings,
            random: Self.numbers([0.6, 1, 0.5])
        )
        #expect(eyes.offset.pitch == 0)
        #expect(eyes.offset.yaw != 0)
        #expect(eyes.timer == 1)
    }

    @Test func anExpressionWithoutARollKeepsTheOffset() {
        var eyes = EyeDrift()
        eyes.advance(
            0, showing: ["MoodNeutral": 1], settings: Self.settings,
            random: Self.numbers([0.9, 1, 1, 0])
        )
        let offset = eyes.offset
        eyes.advance(
            9, showing: ["CombatAnger": 1], settings: Self.settings, random: Self.numbers([0])
        )
        #expect(eyes.offset == offset)
        #expect(eyes.timer < 0)
    }

    /// The eyes move by `fTrackSpeed` a second and stop at the offset.
    @Test func theEyesStepTowardTheOffset() {
        var settings = Self.settings
        settings.trackSpeed = 0.1
        var eyes = EyeDrift()
        let aside = Self.numbers([0.9, 1, 1, 1])
        eyes.advance(0, showing: ["MoodNeutral": 1], settings: settings, random: aside)
        #expect(eyes.eye == .forward)
        eyes.advance(0.1, showing: ["MoodNeutral": 1], settings: settings, random: aside)
        #expect(abs(abs(eyes.eye.yaw) - min(0.01, abs(eyes.offset.yaw))) < 1e-5)
        for _ in 0 ..< 10 {
            eyes.advance(0.1, showing: ["CombatAnger": 1], settings: settings, random: aside)
        }
        #expect(abs(eyes.eye.yaw - eyes.offset.yaw) < 1e-5)
    }

    /// Radians over the limit in degrees give each target's share.
    @Test func theWeightsAreSharesOfTheTrackLimits() {
        var settings = Self.settings
        settings.trackSpeed = 100
        settings.eyeTrackXY = 28
        settings.eyeTrackZ = 19
        settings.eyeRanges["Neutral"] = EyeOffsetRange(
            headingMin: 0.1, headingMax: 0.1, pitchMin: -0.02, pitchMax: -0.02
        )
        var eyes = EyeDrift()
        eyes.advance(
            1, showing: ["MoodNeutral": 1], settings: settings, random: Self.numbers([0.9])
        )
        let weights = eyes.weights(settings: settings)
        #expect(abs((weights["LookRight"] ?? 0) - 0.2046) < 0.001)
        #expect(abs((weights["LookDown"] ?? 0) - 0.0603) < 0.001)
        #expect(weights["LookLeft"] == 0 && weights["LookUp"] == 0)
        settings.eyeTrackXY = 0
        eyes.advance(1, showing: ["CombatAnger": 1], settings: settings, random: { 0 })
        #expect(eyes.eye.yaw == 0)
        #expect(eyes.weights(settings: settings)["LookRight"] == 0)
    }
}
