// Every command the app answers, with its positionals and options. The command line
// parses against it, the router rejects arguments it does not list, and `game help`
// prints it, so the three cannot drift apart.

import Foundation

nonisolated public struct AgentCommandSpec: Sendable {
    nonisolated enum OptionKind: Equatable, Sendable {
        /// `--name <value>`.
        case value(String)
        /// `--name` turns it on; it is off when left out.
        case flag
        /// `--no-name` turns it off; it is on when left out.
        case negatedFlag
        /// `--name` or `--no-name`; left out, the app keeps its current state.
        case toggle
    }

    nonisolated struct Option: Sendable {
        /// The request key, in camel case. The command line spells it in kebab case.
        let key: String
        let kind: OptionKind
        let help: String
    }

    nonisolated public struct Positional: Sendable {
        public let key: String
        public let optional: Bool
        let help: String
        /// The command reads the word as typed, so `off` or `007` stays text.
        public var isText = false
    }

    /// The protocol name, such as `state.av`.
    public let name: String
    let summary: String
    public let positionals: [Positional]
    let options: [Option]

    /// Every request key the command reads.
    public var keys: Set<String> {
        Set(positionals.map(\.key) + options.map(\.key))
    }

    func option(_ key: String) -> Option? {
        options.first { $0.key == key }
    }
}

nonisolated public enum AgentCommandCatalog {
    public static let all: [AgentCommandSpec] = session + time + input + state + musicRead + debug
        + console

    private static let byName = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })

    public static func spec(_ name: String) -> AgentCommandSpec? {
        byName[name]
    }

    /// Why the app refuses `request` before running it: an unknown command, or an argument
    /// the command does not read. A misspelled option would otherwise fall back silently.
    public static func refusal(of request: AgentRequest) -> AgentFailure? {
        guard let spec = spec(request.command) else {
            return AgentFailure(.unknownCommand, "unknown command: \(request.command)")
        }
        let unknown = Set(request.args.keys).subtracting(spec.keys).sorted()
        guard let first = unknown.first else { return nil }
        return AgentFailure(.invalidArgument, "\(spec.name): unknown argument \(first)")
    }

    private static let session: [AgentCommandSpec] = [
        command("status", "Running, data root, frame, and paused."),
        command("catalog", "Every command this app answers, with its arguments."),
        command("quit", "Quit the app after the reply."),
        command(
            "screenshot",
            "Save the window's next presented frame, debug view included.",
            options: [
                value("out", "png", "An absolute path. Default: a new .logs/game/ run folder."),
                flag("offscreen", "Render a second frame instead of reading the window."),
                value("size", "WxH", "Render a second frame at this size, 16 to 8192 a side."),
                flag("worldOnly", "Render a second frame without the interface.")
            ]
        ),
        command(
            "events",
            "List the event ring, stream new events, or wait for one kind.",
            options: [
                flag("follow", "Stream events as they happen."),
                value("until", "kind", "Wait for the first event of this kind."),
                value("timeout", "s", "Stop streaming or waiting after this many seconds."),
                value("filter", "kinds", "Only these kinds, comma-separated."),
                value("since", "seq", "Only events after this sequence number.")
            ]
        ),
        command(
            "benchmark",
            "Fly the benchmark tour in the open window; reply when it ends.",
            positionals: [optionalText("preset", "One of quick, standard, or full.")],
            options: [
                value("scenes", "ids", "Scene ids, comma-separated."),
                value("set", "id=value,...", "Player settings for this run, comma-separated."),
                negatedFlag("overlay", "Hide the benchmark overlay."),
                negatedFlag("loadPasses", "Skip the cold and warm load of the first scene."),
                flag("screenshots", "Save PNGs of the start, middle, and end of each scene."),
                flag("windowed", "Show the tour in the window. Default: hidden."),
                flag("fullScreen", "Show the tour full screen."),
                value("size", "WxH", "Frame size in pixels when hidden or windowed."),
                flag("sound", "Play the game's sound. Default: muted."),
                value("capture", "scene", "Write a GPU trace of this scene."),
                value("out", "dir", "An absolute folder for the result."),
                flag("stop", "Stop the running tour and keep the scenes measured so far.")
            ]
        )
    ]

    private static let console: [AgentCommandSpec] = [
        command(
            "console.run", "Run one line in the developer console, as if typed there.",
            positionals: [requiredText("line", "The whole line, quoted, such as 'coc Riverwood'.")]
        ),
        command("console.open", "Show the developer console window."),
        command("console.close", "Hide the developer console window."),
        command(
            "state.console", "The console window, its history, and its last output lines.",
            options: [value("limit", "n", "Output lines to list. Default: 50.")]
        )
    ]

    private static let time: [AgentCommandSpec] = [
        command("time.pause", "Pause the simulation."),
        command("time.resume", "Resume the simulation."),
        command(
            "time.step",
            "Pause, then run this many frames.",
            positionals: [optional("n", "Frames, 1 to 100000. Default: 1.")],
            options: [
                value("seconds", "s", "Seconds per frame, up to 0.1. Default: 1/60."),
                negatedFlag("draw", "Run the frames without drawing, as fast as they run.")
            ]
        ),
        command(
            "time.scale",
            "Run the clock this many times faster.",
            positionals: [required("x", "0 to 16.")]
        )
    ]

    private static let input: [AgentCommandSpec] = [
        command(
            "input.press", "Press an action.", positionals: [requiredText("action", actionHelp)]
        ),
        command(
            "input.release", "Release a held action.",
            positionals: [requiredText("action", actionHelp)]
        ),
        command(
            "input.hold",
            "Hold an action for some frames or seconds, then release it.",
            positionals: [requiredText("action", actionHelp)],
            options: [
                value("frames", "n", "Frames to hold, 1 to 100000."),
                value("seconds", "s", "Seconds to hold, up to 600.")
            ]
        ),
        command(
            "input.walk",
            "Walk the player to a reference or a point along the navmesh; reply on arrival.",
            options: [
                value("ref", "ref", "A placed reference: player, target, or a hex FormID."),
                value("pos", "x,y,z", "A point in the current cell or worldspace."),
                value("radius", "units", "How near counts as there. Default: 96."),
                value("seconds", "s", "Give up after this long, up to 600. Default: 120.")
            ]
        ),
        command(
            "input.look",
            "Turn the camera.",
            options: [
                value("dx", "deg", "Degrees to turn right."),
                value("dy", "deg", "Degrees to look up.")
            ]
        ),
        command(
            "input.select",
            "Select the open menu's row with this label, or pick a message box button.",
            positionals: [requiredText("label", "The row label, such as a message box button.")]
        ),
        command(
            "input.text", "Type into the open menu that takes text.",
            positionals: [requiredText("text", "The text.")]
        ),
        command(
            "input.scroll", "Turn the mouse wheel: the open map, else the camera zoom.",
            positionals: [required("steps", "Steps, -20 to 20; positive zooms in.")]
        ),
        command(
            "input.key", "Press and release one keyboard key, as in the game window.",
            positionals: [required(
                "key",
                "A key name such as Space or E, or a scan code such as 0x39."
            )]
        ),
        command(
            "input.point", "Move the cursor over the open menu.", options: viewPoint
        ),
        command("input.click", "Click the open menu.", options: viewPoint)
    ]

    private static let actionHelp = "An action, such as forward, jump, activate, or menuAccept."

    private static let viewPoint = [
        value("x", "0..1", "Fraction of the view width, from the left."),
        value("y", "0..1", "Fraction of the view height, from the top.")
    ]

    static func command(
        _ name: String,
        _ summary: String,
        positionals: [AgentCommandSpec.Positional] = [],
        options: [AgentCommandSpec.Option] = []
    ) -> AgentCommandSpec {
        AgentCommandSpec(name: name, summary: summary, positionals: positionals, options: options)
    }

    static func value(_ key: String, _ valueName: String, _ help: String) -> AgentCommandSpec
        .Option
    {
        .init(key: key, kind: .value(valueName), help: help)
    }

    static func flag(_ key: String, _ help: String) -> AgentCommandSpec.Option {
        .init(key: key, kind: .flag, help: help)
    }

    static func negatedFlag(_ key: String, _ help: String) -> AgentCommandSpec.Option {
        .init(key: key, kind: .negatedFlag, help: help)
    }

    static func toggle(_ key: String, _ help: String) -> AgentCommandSpec.Option {
        .init(key: key, kind: .toggle, help: help)
    }

    static func required(_ key: String, _ help: String) -> AgentCommandSpec.Positional {
        .init(key: key, optional: false, help: help)
    }

    static func optional(_ key: String, _ help: String) -> AgentCommandSpec.Positional {
        .init(key: key, optional: true, help: help)
    }

    static func requiredText(_ key: String, _ help: String) -> AgentCommandSpec.Positional {
        .init(key: key, optional: false, help: help, isText: true)
    }

    static func optionalText(_ key: String, _ help: String) -> AgentCommandSpec.Positional {
        .init(key: key, optional: true, help: help, isText: true)
    }
}
