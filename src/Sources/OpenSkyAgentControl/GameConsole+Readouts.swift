// What the console prints for `help`, offers for Tab, and answers for `state console`.

import Foundation

extension GameConsole {
    func helpLines(_ topic: [String]) -> [String] {
        if !topic.isEmpty {
            if ConsoleRoute.isGameCommand(topic, commands: commands) || topic.first == "game" {
                let words = topic.first == "game" ? Array(topic.dropFirst()) : topic
                return (AgentCommandHelp.text(for: ["help"] + words, commands: commands) ?? "")
                    .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            }
            return [
                "'openskycli help \(topic.joined(separator: " "))' prints the CLI help:",
                "type: openskycli help \(topic.joined(separator: " "))"
            ]
        }
        return [
            "Three kinds of line run here:",
            "  game commands, as 'openskycli game' takes them, such as: state player",
            "  classic console commands: \(ConsoleClassicCommands.names.joined(separator: ", "))",
            "  any other openskycli command, such as: record WEAP IronSword",
            "help <game command> shows its options; 'help state' lists the state reads.",
            "'openskycli help' lists the CLI commands.",
            "clear empties this view; history lists the lines.",
            "Up and Down recall lines, Tab completes, Esc stops a running line."
        ]
    }

    /// Lines that `prefix` can become, for Tab: game commands, classic commands, and
    /// console words, each as the whole line.
    public func completions(for prefix: String) -> [String] {
        let lower = prefix.lowercased()
        let names = commands.specs.map { $0.name.replacingOccurrences(of: ".", with: " ") }
            + ConsoleClassicCommands.names + ["clear", "help", "history", "openskycli"]
        return Array(Set(names.filter { $0.hasPrefix(lower) && $0 != lower })).sorted()
    }

    /// The `state console` read.
    public func snapshot(limit: Int) -> AgentJSON {
        .object([
            "shown": .bool(isShown),
            "busy": .bool(isBusy),
            "history": .array(history.suffix(20).map { .string($0) }),
            "lines": .array(entries.suffix(max(0, limit)).map { entry in
                .object(["kind": .string(entry.kind.rawValue), "text": .string(entry.text)])
            })
        ])
    }
}
