// The script log: the errors and warnings of the VM itself, in the game's words
// (docs/skyrim/scripting/papyrus-log.md#errors).

import Foundation
import OpenSkyFormatsCore

final class PapyrusScriptLog {
    private static let logger = EngineLogger(
        subsystem: Bundle.main.bundleIdentifier ?? "OpenSky", category: "PapyrusScript"
    )

    /// The newest lines, oldest first.
    let lines = PapyrusNativeLog()

    func error(_ text: String) {
        append("error: \(text)")
    }

    func warning(_ text: String) {
        append("warning: \(text)")
    }

    private func append(_ line: String) {
        lines.append(line)
        Self.logger.info("\(line, privacy: .public)")
    }
}
