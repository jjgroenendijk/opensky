// Which sound files stay loaded after their plays (docs/skyrim/formats/sound.md#sndr).

import Foundation
@testable import OpenSkyAudio
import OpenSkyFormatsTesting
import OpenSkyGameData
import Synchronization
import Testing

nonisolated private final class ReadLog: Sendable {
    let paths = Mutex([String]())

    func load(_ path: String) throws -> AudioFileAsset {
        paths.withLock { $0.append(path) }
        return try AudioFileAsset(data: WAVFixture.file(
            channels: 1, sampleRate: 44100, bits: 16, samples: [0, 1, 0]
        ))
    }
}

@MainActor
struct AudioAssetLoaderTests {
    /// Plays `path` once with each rank and returns how often the file was read.
    private func reads(_ ranks: [SoundLoadRank]) -> Int {
        let log = ReadLog()
        let loader = AudioAssetLoader(worker: ImmediateAssetLoadWorker(load: log.load))
        var plays = 0
        for rank in ranks {
            loader.request("a.wav", rank: rank) { result in
                plays += (try? result.get()) == nil ? 0 : 1
            }
            loader.drain()
        }
        #expect(plays == ranks.count)
        return log.paths.withLock { $0.count }
    }

    @Test func onlyTheLowestRankIsReadAgain() {
        #expect(reads([.atOnce, .atOnce]) == 1)
        #expect(reads([.background, .background]) == 1)
        #expect(reads([.backgroundNotKept, .backgroundNotKept]) == 2)
        #expect(reads([.atOnce, .backgroundNotKept, .atOnce]) == 1)
    }
}
