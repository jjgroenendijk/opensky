// Where one console line goes: a game command the app answers itself, a classic
// Skyrim console command turned into one, a console word such as `clear`, or a run
// of the bundled `openskycli`. See docs/opensky/tools/game-console.md.

import Foundation

nonisolated public enum ConsoleRoute: Equatable, Sendable {
    /// `openskycli game` words, run in the app.
    case game([String])
    /// `openskycli` arguments, run as a separate process.
    case cli([String])
    case clear
    case help([String])
    case history
    /// A line the console refuses, with the reason.
    case refused(String)

    /// Bare game command words win over a CLI command of the same name, such as
    /// `benchmark`; `openskycli benchmark` reaches the CLI one.
    public static func of(
        _ words: [String], commands: AgentCommandList = .builtIn
    ) -> Self {
        guard let first = words.first else { return .refused("type a command") }
        switch first.lowercased() {
        case "clear", "cls": return .clear
        case "history": return .history
        case "help", "?": return .help(Array(words.dropFirst()))
        case "game": return words.count > 1 ? .game(Array(words.dropFirst())) : .help([])
        case "openskycli":
            let rest = Array(words.dropFirst())
            if rest.first == "game" {
                return rest.count > 1 ? .game(Array(rest.dropFirst())) : .help([])
            }
            return .cli(rest)
        default: break
        }
        if isGameCommand(words, commands: commands) {
            return .game(words)
        }
        if let classic = ConsoleClassicCommands.translate(words) {
            return classic
        }
        return .cli(words)
    }

    static func isGameCommand(_ words: [String], commands: AgentCommandList) -> Bool {
        guard let first = words.first else { return false }
        if commands.spec(first) != nil {
            return true
        }
        return words.count > 1 && commands.spec("\(first).\(words[1])") != nil
    }
}

/// The best-known commands of the game's own console, as UESP "Skyrim:Console" lists
/// them, turned into the `debug` command that does the same.
nonisolated public enum ConsoleClassicCommands {
    /// The names `help` lists and Tab completes.
    public static let names = [
        "coc", "cow", "fw", "sw", "setstage", "set", "additem", "removeitem", "setav",
        "forceav", "modav", "kill", "resurrect", "addperk", "removeperk", "showracemenu",
        "qqq"
    ]

    /// Classic commands OpenSky has no `debug` command for yet.
    static let notBuilt: Set = ["tgm", "tcl", "tfc", "tm", "tai", "tcai", "unlock", "lock"]

    /// Nil when the first word is no classic command. `player.additem` and
    /// `00012EB7.kill` name the reference before the dot; with none, the target
    /// under the crosshair takes the place of the console's selected reference.
    public static func translate(_ words: [String]) -> ConsoleRoute? {
        guard let first = words.first else { return nil }
        let (reference, typedName) = split(first)
        let name = typedName.lowercased()
        let args = Array(words.dropFirst())
        if notBuilt.contains(name) {
            return .refused("\(name) is not built in OpenSky yet")
        }
        if let world = worldCommand(name, args) {
            return world
        }
        switch name {
        case "additem", "removeitem":
            return item(name, args, reference: reference.map(playerName) ?? "target")
        case "setav", "forceav", "modav":
            return actorValue(name, args, reference: reference.map(playerName) ?? "target")
        case "kill", "resurrect":
            return .game(["debug", name, reference.map(playerName) ?? args.first ?? "target"])
        case "addperk", "removeperk":
            return needs(args, 1, "\(name) <perk>")
                ?? .game(["debug", "perk", args[0], name == "addperk" ? "on" : "off"])
        default:
            return nil
        }
    }

    /// Commands about the world rather than one reference.
    private static func worldCommand(_ name: String, _ args: [String]) -> ConsoleRoute? {
        switch name {
        case "coc":
            needs(args, 1, "coc <cell>") ?? .game(["debug", "teleport", "--cell", args[0]])
        case "cow":
            needs(args, 3, "cow <worldspace> <x> <y>") ?? .game([
                "debug", "teleport", "--worldspace", args[0], "--x", args[1], "--y", args[2]
            ])
        case "fw", "sw", "forceweather", "setweather":
            needs(args, 1, "\(name) <weather>") ?? .game(["debug", "weather", args[0]])
        case "setstage":
            needs(args, 2, "setstage <quest> <stage>")
                ?? .game(["debug", "quest", args[0], args[1]])
        case "set":
            setGlobal(args)
        case "showracemenu":
            .game(["debug", "racemenu"])
        case "qqq", "quitgame":
            .game(["quit"])
        default:
            nil
        }
    }

    private static func split(_ word: String) -> (reference: String?, name: String) {
        guard let dot = word.lastIndex(of: ".") else { return (nil, word) }
        return (String(word[..<dot]), String(word[word.index(after: dot)...]))
    }

    /// `Player.AddItem` names the player as the commands take it.
    private static func playerName(_ reference: String) -> String {
        reference.lowercased() == "player" ? "player" : reference
    }

    private static func needs(_ args: [String], _ count: Int, _ usage: String) -> ConsoleRoute? {
        args.count >= count ? nil : .refused("usage: \(usage)")
    }

    /// Only `set gamehour to <h>` has a `debug` command; other globals do not.
    private static func setGlobal(_ args: [String]) -> ConsoleRoute {
        guard args.count == 3, args[1].lowercased() == "to" else {
            return .refused("usage: set gamehour to <hour>")
        }
        guard args[0].lowercased() == "gamehour" else {
            return .refused("set: only gamehour can be set yet")
        }
        return .game(["debug", "time", args[2]])
    }

    private static func item(_ name: String, _ args: [String], reference: String) -> ConsoleRoute {
        if let refusal = needs(args, 1, "\(name) <item> [count]") {
            return refusal
        }
        let count = args.count > 1 ? args[1] : "1"
        let signed = name == "removeitem" ? "-\(count)" : count
        return .game(["debug", "item", args[0], "--count", signed, "--ref", reference])
    }

    private static func actorValue(
        _ name: String, _ args: [String], reference: String
    ) -> ConsoleRoute {
        if let refusal = needs(args, 2, "\(name) <actor value> <value>") {
            return refusal
        }
        let option = name == "modav" ? "--mod" : "--value"
        return .game(["debug", "av", args[0], option, args[1], "--ref", reference])
    }
}
