// The small random eye movements of a face. The strongest expression picks the range and the
// time to the next roll (docs/skyrim/actors/face-morphs.md#eye-movement).

import Foundation

nonisolated struct EyeDrift: Equatable, Sendable {
    /// Where the eyes point, in radians. Positive yaw looks right, positive pitch looks up.
    private(set) var eye = HeadLook.forward
    private(set) var offset = HeadLook.forward
    /// Seconds to the next roll.
    private(set) var timer: Float = 0

    /// How one group of expressions rolls.
    struct Roll: Equatable {
        let range: String
        var straightChance: Float = 0.3
        var straightSeconds: ClosedRange<Float>
        var otherSeconds: ClosedRange<Float> = 0.5 ... 1.5
        var turnsPitch = true
    }

    /// The first one wins a tie.
    static let expressions = [
        "DialogueAnger", "DialogueFear", "DialogueHappy", "DialogueSad", "DialogueSurprise",
        "DialoguePuzzled", "DialogueDisgusted", "MoodNeutral", "MoodAnger", "MoodFear",
        "MoodHappy", "MoodSad", "MoodSurprise", "MoodPuzzled", "MoodDisgusted", "CombatAnger",
        "CombatShout"
    ]

    static func strongest(of weights: [String: Float]) -> String? {
        var best: (name: String, weight: Float)?
        for name in expressions {
            if let weight = weights[name], weight > best?.weight ?? 0 {
                best = (name, weight)
            }
        }
        return best?.name
    }

    /// Nil for an expression that keeps the last offset.
    static func roll(for expression: String?) -> Roll? {
        switch expression {
        case nil, "DialogueAnger", "MoodAnger":
            Roll(range: "Angry", straightSeconds: 2 ... 3)
        case "MoodNeutral":
            Roll(range: "Neutral", straightSeconds: 3 ... 4)
        case "DialogueHappy", "DialogueSurprise", "MoodHappy":
            Roll(range: "Happy", straightSeconds: 3 ... 4)
        case "DialogueSad", "MoodSad":
            Roll(range: "Sad", straightSeconds: 2 ... 3, otherSeconds: 2 ... 3)
        case "DialogueFear", "MoodFear":
            Roll(
                range: "Fear", straightChance: 0.5, straightSeconds: 0.5 ... 1.5,
                turnsPitch: false
            )
        default:
            nil
        }
    }

    /// One update of the face that shows `expressions`. `random` gives numbers in 0 ..< 1.
    mutating func advance(
        _ elapsed: Float, showing expressions: [String: Float], settings: FaceAnimationSettings,
        random: () -> Float
    ) {
        timer -= elapsed
        if timer <= 0, let roll = Self.roll(for: Self.strongest(of: expressions)) {
            pick(roll, range: settings.eyeRanges[roll.range] ?? .still, random: random)
        }
        let step = max(settings.trackSpeed * elapsed, 0)
        eye.yaw = Self.moved(eye.yaw, to: offset.yaw, step: step, limit: settings.eyeTrackXY)
        eye.pitch = Self.moved(eye.pitch, to: offset.pitch, step: step, limit: settings.eyeTrackZ)
    }

    private mutating func pick(_ roll: Roll, range: EyeOffsetRange, random: () -> Float) {
        let isStraight = random() < roll.straightChance
        if isStraight {
            offset = .forward
        } else {
            offset.yaw = HeadTrackingCore.lerp(range.headingMin, range.headingMax, random())
            offset.pitch = roll.turnsPitch
                ? HeadTrackingCore.lerp(range.pitchMin, range.pitchMax, random()) : 0
        }
        let seconds = isStraight ? roll.straightSeconds : roll.otherSeconds
        timer = HeadTrackingCore.lerp(seconds.lowerBound, seconds.upperBound, random())
    }

    /// `limit` is in degrees.
    private static func moved(
        _ angle: Float, to goal: Float, step: Float, limit: Float
    ) -> Float {
        let next = angle + min(max(goal - angle, -step), step)
        let most = max(limit, 0) * .pi / 180
        return min(max(next, -most), most)
    }

    /// The four `Look` targets that show the eyes; a full weight is the eye track limit.
    func weights(settings: FaceAnimationSettings) -> [String: Float] {
        func share(_ angle: Float, of limit: Float) -> Float {
            limit > 0 ? min(abs(angle) * 180 / .pi / limit, 1) : 0
        }
        let heading = share(eye.yaw, of: settings.eyeTrackXY)
        let pitch = share(eye.pitch, of: settings.eyeTrackZ)
        return [
            "LookRight": eye.yaw >= 0 ? heading : 0, "LookLeft": eye.yaw < 0 ? heading : 0,
            "LookUp": eye.pitch >= 0 ? pitch : 0, "LookDown": eye.pitch < 0 ? pitch : 0
        ]
    }
}
