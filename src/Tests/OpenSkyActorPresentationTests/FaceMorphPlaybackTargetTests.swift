// Face playback sends its weights to every bound morph target and refuses unknown ones.

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

struct FaceMorphPlaybackTargetTests {
    @Test func aWeightReachesTheBoundTarget() {
        let target = FakeFaceMorphTarget(targetNames: ["Blink"])
        let playback = FaceMorphPlayback(
            actor: FormID(0x7), bindings: [ObjectIdentifier(target): target],
            pairedPaths: [], misses: []
        )
        #expect(playback.setWeight(0.5, for: "Blink"))
        #expect(!playback.setWeight(1, for: "Smile"))
        #expect(playback.unknownTargetCount == 1)
        #expect(target.uploads.last?["Blink"] == 0.5)
    }
}

extension FaceMorphPlaybackTargetTests {
    private static func face() -> (target: FakeFaceMorphTarget, playback: FaceMorphPlayback) {
        let target = FakeFaceMorphTarget(targetNames: ["Blink", "LookLeft", "LookRight"])
        return (target, FaceMorphPlayback(
            actor: FormID(0x7), bindings: [ObjectIdentifier(target): target],
            pairedPaths: [], misses: []
        ))
    }

    /// The drift goes over a lip track. Eyes that stand still give way to one.
    @Test func theEyeDriftCoversTheOtherLayersUntilALipTrackTakesHeldEyes() {
        let (target, playback) = Self.face()
        playback.setLipWeights(["LookRight": 0.7])
        let drift = FaceEyeShapes.driven(["LookRight": 0.2, "LookLeft": 0, "Unknown": 1])
        #expect(playback.setExpressionWeights(["Blink": 0.5], eyes: drift))
        #expect(target.uploads.last?["LookRight"] == 0.2)
        #expect(!playback.setExpressionWeights(["Blink": 0.5], eyes: drift))
        #expect(playback.setExpressionWeights(["Blink": 0.5], eyes: .held))
        #expect(target.uploads.last?["LookRight"] == 0.7)
    }

    @Test func heldEyesKeepTheirLastDriftAndFreeEyesDropIt() {
        let (target, playback) = Self.face()
        playback.setExpressionWeights([:], eyes: .driven(["LookLeft": 0.3]))
        #expect(!playback.setExpressionWeights([:], eyes: .held))
        #expect(target.uploads.last?["LookLeft"] == 0.3)
        playback.setLipWeights(["LookLeft": 0.9])
        #expect(target.uploads.last?["LookLeft"] == 0.9)
        playback.setExpressionWeights([:], eyes: .driven(["LookLeft": 0.3]))
        #expect(playback.setExpressionWeights([:], eyes: .free))
        #expect(target.uploads.last?["LookLeft"] == 0.9)
    }
}
