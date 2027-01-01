// The text of one script log message (docs/skyrim/scripting/papyrus-log.md).

import Foundation

nonisolated enum ScriptLogSeverity: String, Sendable {
    case info
    case warning
    case error

    /// The severity a script passes, or nil outside 0 to 2.
    init?(papyrus value: Int32) {
        switch value {
        case 0: self = .info
        case 1: self = .warning
        case 2: self = .error
        default: return nil
        }
    }

    static func rangeError(_ value: Int32) -> String {
        "Trace error severity is out of range: \(UInt32(bitPattern: value))"
    }
}

nonisolated enum ScriptLogMessage {
    static let unknownSelf = "<unknown self>"
    static let nativeFile = "<native>"
    /// Stands for the file of a function that runs from the copy in a save.
    static let savedFile = "<savegame>"
    private static let emptyStack = "<empty stack>"
    private static let truncatedStack = "<truncated stack>"
    /// A longer message ends its stack lines.
    private static let stackLimit = 1004
    /// What the first word, the text, and `stack:` may hold together.
    private static let headLimit = 1001
    /// The text of an error about an object is cut here.
    static let objectErrorLimit = 79
    /// The text of an object is cut here.
    static let objectTextLimit = 259

    /// The severity, the text, and the call stack, innermost first.
    static func text(_ severity: ScriptLogSeverity, _ text: String, stack: [String]) -> String {
        let start = "\(severity.rawValue): "
        let stackWord = "\nstack:"
        let room = headLimit - start.count - stackWord.count
        var message = start + text.prefix(room) + stackWord
        for line in stack.isEmpty ? [emptyStack] : stack {
            let next = "\n\t" + line
            guard message.count + next.count <= stackLimit else {
                if message.count + 2 <= stackLimit {
                    message += "\n\t"
                }
                return message + "\n\t" + truncatedStack
            }
            message += next
        }
        return message
    }

    /// `script` is the script of the object, and `file` holds the function.
    static func stackLine(
        object: String?, script: String, function: String, file: String, line: Int? = nil
    ) -> String {
        "\(object ?? unknownSelf).\(script).\(function)() - \"\(file)\" "
            + "Line \(line.map(String.init) ?? "?")"
    }

    static func objectError(_ text: String, object: String?) -> String {
        "\(object ?? "None"): \(text.prefix(objectErrorLimit))."
    }

    /// `[12/22/2026 - 03:04:05PM]`, in the time zone of `calendar`.
    static func timeStamp(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents(
            [.month, .day, .year, .hour, .minute, .second], from: date
        )
        let hour = parts.hour ?? 0
        func two(_ value: Int?) -> String {
            let text = String(value ?? 0)
            return text.count < 2 ? "0" + text : text
        }
        let day = "\(two(parts.month))/\(two(parts.day))/\(parts.year ?? 0)"
        let time = "\(two(hour % 12 == 0 ? 12 : hour % 12)):\(two(parts.minute))"
        return "[\(day) - \(time):\(two(parts.second))\(hour < 12 ? "AM" : "PM")]"
    }
}
