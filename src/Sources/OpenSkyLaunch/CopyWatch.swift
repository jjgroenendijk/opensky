// Tells a copy that still runs from one that is done. iOS does not report the end of a
// cable copy, so the app compares the size of the files between two looks.

import OpenSkyGameData

nonisolated public struct CopyProgress: Equatable, Sendable {
    public var bytes: Int64
    /// A cable copy can keep a file at zero bytes until its last byte has arrived.
    public var hasEmptyFiles: Bool

    public init(bytes: Int64, hasEmptyFiles: Bool) {
        self.bytes = bytes
        self.hasEmptyFiles = hasEmptyFiles
    }
}

nonisolated public struct CopyWatch: Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        /// No game files yet.
        case waiting
        case copying(bytes: Int64)
        /// The size stopped changing, so the files can be checked now.
        case settled(bytes: Int64)
    }

    /// Looks in a row with one size before the copy counts as done. A cable copy can
    /// pause shortly between two files, so a copy that was seen growing needs more. An
    /// empty file may be a large one on its way, which takes minutes over a slow cable.
    private func steadyLooks(hasEmptyFiles: Bool) -> Int {
        if hasEmptyFiles { 90 } else if hasGrown { 4 } else { 2 }
    }

    private var hasGrown = false
    private var lastBytes: Int64?
    private var looks = 0

    public init() {}

    /// `progress` is nil when no game files were found.
    public mutating func observe(_ progress: CopyProgress?) -> Step {
        guard let progress else {
            self = CopyWatch()
            return .waiting
        }
        let bytes = progress.bytes
        if let lastBytes, lastBytes != bytes {
            hasGrown = true
        }
        looks = bytes == lastBytes ? looks + 1 : 1
        lastBytes = bytes
        return looks >= steadyLooks(hasEmptyFiles: progress.hasEmptyFiles)
            ? .settled(bytes: bytes) : .copying(bytes: bytes)
    }

    /// The bytes the phone still lacks for a full copy, or nil when they fit.
    public static func shortfall(copied: Int64, free: Int64) -> Int64? {
        let needed = max(0, CopiedGameFiles.expectedBytes - copied)
        return needed > free ? needed - free : nil
    }
}
