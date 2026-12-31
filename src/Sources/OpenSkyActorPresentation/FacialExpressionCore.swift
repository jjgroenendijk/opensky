// The automatic face: a dialogue emotion held on the speaker's face, and blinking.
// Target names are the expression TRI's own (`DialogueAnger`, `BlinkLeft`, ...), read from the head
// TRI on the install. See docs/skyrim/actors/face-morphs.md.

import Foundation
public import OpenSkyFormatsESM

nonisolated public enum FacialExpressionCore {
    /// The TRI target an `INFO` `TRDT` emotion shows, at `value` out of 100.
    /// Neutral shows nothing.
    public static func emotionWeights(
        _ emotion: TopicInfo.ResponseEmotion, value: UInt32
    ) -> [String: Float] {
        weights("Dialogue", emotion, value: value)
    }

    /// The `Mood*` target the same emotion shows once its line is over.
    public static func moodWeights(
        _ emotion: TopicInfo.ResponseEmotion, value: UInt32
    ) -> [String: Float] {
        weights("Mood", emotion, value: value)
    }

    private static func weights(
        _ group: String, _ emotion: TopicInfo.ResponseEmotion, value: UInt32
    ) -> [String: Float] {
        let name: String? = switch emotion {
        case .anger: "Anger"
        case .disgust: "Disgusted"
        case .fear: "Fear"
        case .sad: "Sad"
        case .happy: "Happy"
        case .surprise: "Surprise"
        case .puzzled: "Puzzled"
        case .neutral, .unknown: nil
        }
        guard let name else { return [:] }
        return [group + name: Float(min(value, 100)) / 100]
    }

    /// How closed both eyes are `elapsed` seconds into a blink, 0 to 1: closing over the
    /// down time, then opening over the up time.
    static func blinkClosure(elapsed: Float, settings: FaceAnimationSettings) -> Float {
        let down = max(settings.blinkDownTime, 0)
        let up = max(settings.blinkUpTime, 0)
        guard elapsed.isFinite, elapsed >= 0, elapsed < down + up else { return 0 }
        if elapsed < down {
            return elapsed / down
        }
        return up > 0 ? 1 - (elapsed - down) / up : 0
    }

    /// `current` moved toward `goal` by at most `step` on each target; a target missing
    /// from one side counts as 0.
    public static func ease(
        _ current: [String: Float], toward goal: [String: Float], step: Float
    ) -> [String: Float] {
        var result: [String: Float] = [:]
        for name in Set(current.keys).union(goal.keys) {
            let from = current[name] ?? 0
            let to = goal[name] ?? 0
            let next = from + min(max(to - from, -step), step)
            if next > 0 {
                result[name] = next
            }
        }
        return result
    }

    public static func blinkWeights(_ closed: Float) -> [String: Float] {
        closed > 0 ? ["BlinkLeft": closed, "BlinkRight": closed] : [:]
    }

    /// One frame's automatic weights: the emotion, plus a blink on top.
    public static func weights(
        emotion: [String: Float], blink: Float
    ) -> [String: Float] {
        emotion.merging(blinkWeights(blink)) { max($0, $1) }
    }
}
