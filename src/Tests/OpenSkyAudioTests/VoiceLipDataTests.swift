// The lip part of a `.fuz` line, read before its audio starts.

import Foundation
import OpenSkyAudio
import OpenSkyFormatsTesting
import Testing

struct VoiceLipDataTests {
    @Test func aLineGivesItsLipBytesAndABrokenOneGivesNone() {
        #expect(WorldAudioEngine.lipData(fuzData: FUZFixture.file(lipByteCount: 8))
            == FUZFixture.lip(byteCount: 8))
        #expect(WorldAudioEngine.lipData(fuzData: FUZFixture.file(lipByteCount: 0)) == nil)
        #expect(WorldAudioEngine.lipData(fuzData: Data("nope".utf8)) == nil)
    }
}
