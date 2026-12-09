// A wrapping file source passes the resource index and the warm-up hints to its base,
// and a plain source answers them with nothing.

import Foundation
import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyGameData
import Synchronization
import Testing

nonisolated private final class RecordingFiles: WrappingFileSource {
    let base: any GameFileSource = InMemoryFileSource()
    let calls = Mutex<[String]>([])

    func exists(_ path: String) -> Bool {
        base.exists(path)
    }

    func contents(forPath path: String) throws -> Data {
        try base.contents(forPath: path)
    }

    func archivePath(for _: ArchiveResourceID) -> String? {
        calls.withLock { $0.append("archivePath") }
        return "textures\\a.dds"
    }

    func buildResourceIndexIfNeeded() {
        calls.withLock { $0.append("index") }
    }

    func warmUp(path: String) {
        calls.withLock { $0.append("warm \(path)") }
    }
}

struct WrappingFileSourceTests {
    private let id = ArchiveResourceID(path: "textures\\a.dds")

    @Test func phaseTimedSourcePassesIndexAndHintsToItsBase() {
        let base = RecordingFiles()
        let files = PhaseTimedFileSource(base: base, recorder: LoadPhaseRecorder())

        #expect(files.archivePath(for: id) == "textures\\a.dds")
        files.buildResourceIndexIfNeeded()
        files.warmUp(path: "textures\\a.dds")

        #expect(base.calls.withLock { $0 } == ["archivePath", "index", "warm textures\\a.dds"])
    }

    @Test func plainSourceHasNoResourceIndex() {
        let files = InMemoryFileSource(files: ["textures\\a.dds": Data()])
        files.buildResourceIndexIfNeeded()
        files.warmUp(path: "textures\\a.dds")

        #expect(files.archivePath(for: id) == nil)
    }
}
