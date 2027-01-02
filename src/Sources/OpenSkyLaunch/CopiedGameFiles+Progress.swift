// How much of the game is copied to the phone so far.

public import Foundation
import OpenSkyFormatsCore
public import OpenSkyGameData

nonisolated extension CopiedGameFiles {
    /// What is copied so far. The game keeps its large files directly in `Data`.
    public func progress(fileManager: FileManager = .default) -> CopyProgress {
        var progress = CopyProgress(bytes: 0, hasEmptyFiles: false)
        for name in Self.contents(of: dataURL, fileManager: fileManager) {
            let path = dataURL.appending(path: name).path(percentEncoded: false)
            let size = attemptIfPresent {
                try fileManager.attributesOfItem(atPath: path)[.size] as? Int64
            }
            progress.bytes += size ?? 0
            progress.hasEmptyFiles = progress.hasEmptyFiles || size == 0
        }
        return progress
    }
}
