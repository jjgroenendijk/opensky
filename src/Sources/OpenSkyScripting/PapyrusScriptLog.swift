// The script log: the errors and warnings of the VM itself, in the game's words
// (docs/skyrim/scripting/papyrus-log.md#errors).

import Foundation
import OpenSkyFormatsCore

final class PapyrusScriptLog {
    private static let logger = EngineLogger(
        subsystem: Bundle.main.bundleIdentifier ?? "OpenSky", category: "PapyrusScript"
    )

    /// The newest lines, oldest first and without their stacks.
    let lines = PapyrusNativeLog()
    /// The lines the system log shows already. A script that fails in a loop writes the same
    /// line thousands of times, and each system log line costs far more than the failed call.
    private(set) var shownLines: Set<String> = []
    private static let shownLineLimit = 1024
    /// The log files. Nil writes none.
    var book: ScriptLogBook?

    var showsLines: Bool {
        book?.options.loadsLines ?? false
    }

    /// A message with no stack lines.
    func write(_ severity: ScriptLogSeverity, _ text: String) {
        let line = note(severity, text)
        book?.write(line)
    }

    /// `stack` runs only when the message goes to a file.
    func write(_ severity: ScriptLogSeverity, _ text: String, stack: () -> [String]) {
        note(severity, text)
        guard let book, book.options.isLogging else { return }
        book.write(ScriptLogMessage.text(severity, text, stack: stack()))
    }

    /// Keeps the line, and shows it in the system log the first time.
    @discardableResult
    private func note(_ severity: ScriptLogSeverity, _ text: String) -> String {
        let line = "\(severity.rawValue): \(text)"
        lines.append(line)
        if shownLines.count >= Self.shownLineLimit {
            shownLines.removeAll(keepingCapacity: true)
        }
        if shownLines.insert(line).inserted {
            Self.logger.info("\(line, privacy: .public)")
        }
        return line
    }
}
