// The alpha that a mesh's `AutoPlay` and `AutoLoop` sequences key, one after the other.

import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct NIFAutoplayAlphaTests {
    private static func sequence(
        _ name: String, _ cycle: ControllerCycle, variable: UInt32 = 5, keys: [NIFKey<Float>]
    ) -> NIFSequence {
        NIFSequence(
            name: name,
            timing: ControllerTiming(
                cycle: cycle, frequency: 1, phase: 0, startTime: 0,
                stopTime: keys.last?.time ?? 0
            ),
            textKeys: [],
            tracks: [
                NIFSequenceTrack(target: .node("Root"), channel: .visibility([])),
                NIFSequenceTrack(
                    target: .shaderProperty(block: 4),
                    channel: .shaderFloat(variable: variable, keys: keys)
                )
            ]
        )
    }

    private static let play = sequence("AutoPlay", .clamp, keys: [
        NIFKey(time: 0, value: 0), NIFKey(time: 0.5, value: 0.5), NIFKey(time: 1, value: 0.5)
    ])
    private static let loop = sequence("AutoLoop", .loop, keys: [
        NIFKey(time: 0, value: 0.5), NIFKey(time: 2, value: 1)
    ])

    @Test func autoPlayRunsOnceThenAutoLoopRepeats() throws {
        let alpha = try #require(AutoplayAlpha(sequences: [Self.loop, Self.play]))
        #expect(alpha.value(at: 0) == 0)
        #expect(alpha.value(at: 0.25) == 0.25)
        #expect(alpha.value(at: 0.75) == 0.5)
        #expect(alpha.value(at: 1) == 0.5, "the loop starts when AutoPlay ends")
        #expect(alpha.value(at: 2) == 0.75)
        #expect(alpha.value(at: 4) == 0.75, "the loop starts again")
    }

    @Test func aMissingSequenceOrAnotherValueGivesNone() {
        #expect(AutoplayAlpha(sequences: [Self.play]) == nil)
        let glow = Self.sequence("AutoLoop", .loop, variable: 0, keys: [NIFKey(time: 0, value: 1)])
        #expect(AutoplayAlpha(sequences: [Self.play, glow]) == nil)
    }

    @Test func aCurvedKeyKeepsItsSlopes() {
        let key = NIFKey(
            time: 1, value: Float(2), tangents: NIFKeyTangents(arriving: 3, leaving: 4)
        )
        #expect(key.inFirstPart.value == [2, 0, 0])
        #expect(key.inFirstPart.tangents?.arriving == [3, 0, 0])
        #expect(key.inFirstPart.tangents?.leaving == [4, 0, 0])
    }
}
