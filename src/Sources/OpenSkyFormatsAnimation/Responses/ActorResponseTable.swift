// The `meshes\responses` text files: which engine action each behaviour graph event
// asks for. Layout: docs/skyrim/formats/actor-responses.md.

public import Foundation

nonisolated public enum ActorResponseError: Error, Equatable, Sendable {
    /// The 1-based line that is not `event : action`.
    case malformed(line: Int)
}

/// One response file: graph event names, matched without case, to action names.
nonisolated public struct ActorResponseTable: Equatable, Sendable {
    /// The key whose value names the file to ask when this one lacks an event.
    static let backupKey = "backupresponse"

    /// Action names by lowercased event name.
    public private(set) var actions: [String: String] = [:]
    /// The file name, without extension, that answers the events this file lacks.
    public private(set) var backup: String?

    public init(actions: [String: String] = [:], backup: String? = nil) {
        self.actions = Dictionary(
            actions.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first }
        )
        self.backup = backup
    }

    public init(data: Data) throws(ActorResponseError) {
        // The files are plain ASCII, which Latin-1 always decodes.
        try self.init(text: String(bytes: data, encoding: .isoLatin1) ?? "")
    }

    public init(text: String) throws(ActorResponseError) {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(separator: ":", maxSplits: 1).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else {
                throw .malformed(line: index + 1)
            }
            let key = parts[0].lowercased()
            if key == Self.backupKey {
                backup = parts[1]
            } else if actions[key] == nil {
                actions[key] = parts[1]
            }
        }
    }

    /// The action `event` asks for, from this file, else from `fallback`.
    public func action(for event: String, fallback: ActorResponseTable? = nil) -> String? {
        actions[event.lowercased()] ?? fallback?.action(for: event)
    }
}
