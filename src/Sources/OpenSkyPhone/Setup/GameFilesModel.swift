// Follows the app's Documents folder, where the player copies the game files. The rules
// live in OpenSkyLaunch; this type only looks again every two seconds.

import Foundation
import Observation
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyLaunch

@Observable
final class GameFilesModel {
    enum State: Equatable {
        case waiting
        case copying(bytes: Int64)
        case checked(GameInstallSummary)
        /// The app could not prepare its own folder.
        case failed(String)
    }

    private(set) var state: State = .waiting
    /// The bytes that do not fit on the phone, or nil when there is room.
    private(set) var shortfall: Int64?

    /// The checked game files, once nothing is missing.
    private(set) var readyFiles: CopiedGameFiles?

    private let folder: URL
    private var watch = CopyWatch()
    private var checkedBytes: Int64?
    private var skipsWait = false

    init(folder: URL = .documentsDirectory) {
        self.folder = folder
    }

    var isCopying: Bool {
        if case .copying = state { true } else { false }
    }

    /// Runs while the screen is shown; the view's task cancels it.
    func follow() async {
        do {
            try CopiedGameFiles.prepare(folder: folder)
        } catch {
            state = .failed(error.localizedDescription)
            return
        }
        while !Task.isCancelled {
            await look()
            do {
                try await Task.sleep(for: .seconds(2))
            } catch is CancellationError {
                return
            } catch {
                state = .failed(error.localizedDescription)
                return
            }
        }
    }

    /// Checks the files at the next look, even when the copy may still run.
    func checkNow() {
        checkedBytes = nil
        skipsWait = true
    }

    private func look() async {
        let found = await Self.measure(folder)
        var step = watch.observe(found?.progress)
        if skipsWait, case let .copying(bytes) = step {
            step = .settled(bytes: bytes)
        }
        skipsWait = false
        switch step {
        case .waiting:
            checkedBytes = nil
            readyFiles = nil
            state = .waiting
        case let .copying(bytes):
            checkedBytes = nil
            readyFiles = nil
            state = .copying(bytes: bytes)
        case let .settled(bytes):
            guard bytes != checkedBytes, let found else { return }
            let summary = await GameInstallCheck.check(copied: found.files)
            state = .checked(summary)
            readyFiles = summary.isComplete ? found.files : nil
            checkedBytes = bytes
        }
        shortfall = CopyWatch.shortfall(copied: found?.progress.bytes ?? 0, free: freeBytes())
    }

    private func freeBytes() -> Int64 {
        let values = attempt {
            try folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        }
        return values?.volumeAvailableCapacityForImportantUsage ?? .max
    }

    private struct Found: Sendable {
        let files: CopiedGameFiles
        let progress: CopyProgress
    }

    @concurrent
    private static func measure(_ folder: URL) async -> Found? {
        CopiedGameFiles.find(in: folder).map { Found(files: $0, progress: $0.progress()) }
    }
}
