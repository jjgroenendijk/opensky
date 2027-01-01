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
    /// The log files. Nil writes none.
    var book: ScriptLogBook?

    var showsLines: Bool {
        book?.options.loadsLines ?? false
    }

    /// A message with no stack lines.
    func write(_ severity: ScriptLogSeverity, _ text: String) {
        let line = "\(severity.rawValue): \(text)"
        lines.append(line)
        Self.logger.info("\(line, privacy: .public)")
        book?.write(line)
    }

    /// `stack` runs only when the message goes to a file.
    func write(_ severity: ScriptLogSeverity, _ text: String, stack: () -> [String]) {
        let line = "\(severity.rawValue): \(text)"
        lines.append(line)
        Self.logger.info("\(line, privacy: .public)")
        guard let book, book.options.isLogging else { return }
        book.write(ScriptLogMessage.text(severity, text, stack: stack()))
    }
}
