@testable import OpenSkyActorPresentation
@testable import OpenSkyFormatsAnimation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyWorldInterface
import Synchronization
import Testing

@Suite("Frame-time lip-sync playback")
struct LipSyncPlaybackTests {
    private static let frame = Float(1 / LIPFile.framesPerSecond)

    private func started(at time: Float) throws -> (LipSyncPlayback, LipMorphSink) {
        let morph = LipMorphSink()
        let playback = LipSyncPlayback(faceMorph: morph)
        try playback.start(
            track: LIPFile(data: LIPFixture.file()),
            line: "line",
            animationTime: time
        )
        return (playback, morph)
    }

    @Test("frames step at 30 per second with no blend between them")
    func framesStepWithoutBlend() throws {
        let (playback, morph) = try started(at: 10)
        #expect(playback.update(at: 10) == 1)
        #expect(abs((morph.weights["Aah"] ?? 0) - 0.2) < 0.0001)
        _ = playback.update(at: 10 + Self.frame * 0.9)
        #expect(abs((morph.weights["Aah"] ?? 0) - 0.2) < 0.0001)
        #expect(abs((morph.weights["BigAah"] ?? 0) - 0.4) < 0.0001)
        _ = playback.update(at: 10 + Self.frame * 1.01)
        #expect(abs((morph.weights["Aah"] ?? 0) - 0.8) < 0.0001)
        #expect(playback.snapshot.activeLine == "line")
    }

    @Test("uneven and long frames move the track by the whole frame time")
    func unevenFramesFollowTheFrameTime() throws {
        let (playback, morph) = try started(at: 0)
        let track = try LIPFile(data: LIPFixture.file())
        for time: Float in [0.004, 0.013, 0.031, 0.034, 0.065] {
            _ = playback.update(at: time)
            let expected = track.frame(atTrackTime: Double(time)).values[0]
            #expect(abs((morph.weights["Aah"] ?? 0) - expected) < 0.0001)
            #expect(abs(playback.snapshot.trackTime - Double(time)) < 0.000_01)
        }
    }

    @Test("the track follows the voice clock it is given")
    func theTrackFollowsTheVoiceClock() throws {
        let (playback, _) = try started(at: 0)
        playback.follow(trackTime: 0.15, at: 0.2)
        playback.follow(trackTime: -1, at: 0.2)
        playback.follow(trackTime: .nan, at: 0.2)
        _ = playback.update(at: 0.3)
        #expect(abs(playback.snapshot.trackTime - 0.25) < 0.000_01)
    }

    @Test("the last frame holds 0.2 s past the end, then every weight drops to 0")
    func lastFrameHoldsThenDrops() throws {
        let (playback, morph) = try started(at: 1)
        let end = Float(2) * Self.frame
        _ = playback.update(at: 1 + end + 0.15)
        #expect(playback.snapshot.isHolding)
        #expect(abs((morph.weights["Aah"] ?? 0) - 0.8) < 0.0001)
        _ = playback.update(at: 1 + end + 0.21)
        #expect(morph.weights.isEmpty)
        #expect(playback.snapshot.activeLine == nil)
    }

    @Test("a negative first frame is the audio's lead")
    func negativeFirstFrameLeadsTheAudio() throws {
        let early = try LIPFile(data: LIPFixture.file(body: LIPFixture.body(firstFrame: -2)))
        let late = try LIPFile(data: LIPFixture.file(body: LIPFixture.body(firstFrame: 3)))
        #expect(abs(early.audioLead - 2.0 / 30) < 0.000_001)
        #expect(late.audioLead == 0)
        #expect(early.frameTrackLength == 2.0 / 30)
    }

    @Test("the track's lead keeps it on the face that much longer")
    func theLeadDelaysTheRemoval() throws {
        let morph = LipMorphSink()
        let playback = LipSyncPlayback(faceMorph: morph)
        let track = try LIPFile(data: LIPFixture.file(body: LIPFixture.body(firstFrame: -2)))
        playback.start(track: track, line: "lead", animationTime: 0)
        let removal = Float(track.frameTrackLength + track.audioLead) + 0.2
        _ = playback.update(at: removal - 0.01)
        #expect(playback.snapshot.isHolding)
        _ = playback.update(at: removal + 0.01)
        #expect(playback.snapshot.activeLine == nil)
        #expect(morph.weights.isEmpty)
    }

    @Test("a cut blends the face back to rest over 0.75 s")
    func aCutBlendsToRest() throws {
        let (playback, morph) = try started(at: 0)
        _ = playback.update(at: 0)
        playback.cut(at: 1)
        #expect(playback.snapshot.activeLine == nil)
        #expect(abs((morph.weights["Aah"] ?? 0) - 0.2) < 0.0001)
        _ = playback.update(at: 1.375)
        #expect(abs((morph.weights["Aah"] ?? 0) - 0.1) < 0.0001)
        _ = playback.update(at: 1.76)
        #expect(morph.weights.isEmpty)
        #expect(playback.update(at: 2) == 0)
    }

    @Test("a reset clears the mouth at once")
    func aResetClearsAtOnce() throws {
        let (playback, morph) = try started(at: 0)
        _ = playback.update(at: 0)
        playback.resetToBindPose()
        #expect(morph.weights.isEmpty)
        #expect(playback.update(at: 0.01) == 0)
    }
}

extension LipSyncPlaybackTests {
    @Test("head angles reach the skeleton and clear after the hold")
    func headMotion() throws {
        let morph = LipMorphSink()
        let head = LipHeadSink()
        let playback = LipSyncPlayback(faceMorph: morph, head: head)
        let track = try LIPFile(data: LIPFixture.file(body: LIPFixture.body(cells: [
            .init(frame: 0, slot: 30, value: 0.1),
            .init(frame: 0, slot: 32, value: -0.2)
        ])))
        playback.start(track: track, line: "nod", animationTime: 0)

        _ = playback.update(at: 0)
        #expect(head.speechHeadMotion == LipHeadMotion(pitch: 0.1, roll: 0, yaw: -0.2))
        #expect(playback.snapshot.head == head.speechHeadMotion)

        _ = playback.update(at: Float(track.frameTrackLength) + 0.25)
        #expect(head.speechHeadMotion == .zero)
    }
}

nonisolated private final class LipHeadSink: LipHeadMotionApplying {
    private let motion = Mutex(LipHeadMotion.zero)

    var speechHeadMotion: LipHeadMotion {
        get { motion.withLock { $0 } }
        set { motion.withLock { $0 = newValue } }
    }
}

nonisolated private final class LipMorphSink: LipMorphWeightApplying {
    let actor = FormID(0x14)
    let targetNames = ["Aah", "BigAah"]
    private let recorded = Mutex<[String: Float]>([:])

    var weights: [String: Float] {
        recorded.withLock { $0 }
    }

    @discardableResult
    func setLipWeights(_ weights: [String: Float]) -> Int {
        recorded.withLock { $0 = weights }
        return 1
    }

    @discardableResult
    func clearLipWeights() -> Int {
        recorded.withLock { $0 = [:] }
        return 1
    }
}
