// The script log files on disk, four per log, written off the main actor
// (docs/skyrim/scripting/papyrus-log.md#user-logs).

public import Foundation
import OpenSkyFormatsCore
public import OpenSkyScripting

public final class ScriptLogDisk: ScriptLogFiles {
    private let writer: Writer

    /// `folder` is the `Logs/Script` folder. It is made with the first file.
    public init(folder: URL) {
        writer = Writer(folder: folder)
    }

    /// `~/Library/Application Support/OpenSky/Logs/Script/`.
    public static var defaultFolder: URL {
        URL.applicationSupportDirectory
            .appending(path: "OpenSky/Logs/Script", directoryHint: .isDirectory)
    }

    public func begin(_ log: ScriptLogName, line: String) {
        writer.queue.async { [writer] in writer.begin(log, line: line) }
    }

    public func append(_ line: String, to log: ScriptLogName) {
        writer.queue.async { [writer] in writer.append(line, to: log) }
    }

    public func finish() {
        writer.queue.sync {}
    }
}

/// Runs on its queue only.
nonisolated private final class Writer: Sendable {
    private static let logger = EngineLogger(
        subsystem: Bundle.main.bundleIdentifier ?? "OpenSky", category: "PapyrusScript"
    )
    private static let newestOldFile = 3

    let queue = DispatchQueue(label: "nl.jjgroenendijk.opensky.scriptlog", qos: .utility)
    private let folder: URL

    init(folder: URL) {
        self.folder = folder
    }

    func begin(_ log: ScriptLogName, line: String) {
        do {
            let files = FileManager.default
            try files.createDirectory(
                at: file(of: log, number: 0).deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            for number in stride(from: Self.newestOldFile, through: 0, by: -1) {
                let old = file(of: log, number: number)
                guard files.fileExists(atPath: old.path(percentEncoded: false)) else { continue }
                if number == Self.newestOldFile {
                    try files.removeItem(at: old)
                } else {
                    try files.moveItem(at: old, to: file(of: log, number: number + 1))
                }
            }
            try Data((line + "\n").utf8).write(to: file(of: log, number: 0))
        } catch {
            report(error)
        }
    }

    func append(_ line: String, to log: ScriptLogName) {
        do {
            let handle = try FileHandle(forWritingTo: file(of: log, number: 0))
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data((line + "\n").utf8))
        } catch {
            report(error)
        }
    }

    private func file(of log: ScriptLogName, number: Int) -> URL {
        let path = switch log {
        case .main: "Papyrus"
        case let .user(name): "User/\(name)"
        }
        return folder.appending(path: "\(path).\(number).log", directoryHint: .notDirectory)
    }

    private func report(_ error: any Error) {
        Self.logger.error("[ERROR] script log not written: \("\(error)", privacy: .public)")
    }
}
