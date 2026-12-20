// `profile`: record a frame profile of a fixed start in the live app, and read the
// recordings it wrote (docs/opensky/tools/frame-profiler.md).

public import ArgumentParser

/// Which frames of a recording a report covers.
public struct ProfileFilterOptions: ParsableArguments, Sendable {
    @Option(
        parsing: .unconditional,
        help: ArgumentHelp("Only the recording's frames first to last.", valueName: "first-last")
    )
    public var frames: String?
    @Option(
        parsing: .unconditional,
        help: ArgumentHelp("Only frames while this main quest ran, by editor ID.", valueName: "id")
    )
    public var quest: String?
    @Option(
        parsing: .unconditional,
        help: ArgumentHelp("Only frames at this main quest stage.", valueName: "stage")
    )
    public var questStage: Int?
    @Option(parsing: .unconditional, help: ArgumentHelp("Stages to list.", valueName: "n"))
    public var top = 20

    public init() {}

    /// `--frames` as a range, or nil when left out.
    public var frameRange: ClosedRange<Int>? {
        get throws {
            guard let frames else { return nil }
            let parts = frames.split(separator: "-", omittingEmptySubsequences: false)
            guard
                parts.count == 2, let first = Int(parts[0]), let last = Int(parts[1]),
                first >= 0, first <= last
            else {
                throw ValidationError("--frames expects first-last, such as 100-500, got \(frames)")
            }
            return first ... last
        }
    }

    public func validate() throws {
        _ = try frameRange
        try OptionCheck.atLeast(questStage, 0, "--quest-stage")
        try OptionCheck.range(top, 1 ... 1000, "--top")
    }
}

public struct ProfileArguments: ParsableCommand, Sendable {
    public static let configuration = CommandConfiguration(
        commandName: "profile",
        abstract: "Record, report on, or compare frame profile recordings.",
        subcommands: [Record.self, Report.self, Compare.self]
    )

    public init() {}

    public struct Record: CLICommandArguments {
        public static let configuration = CommandConfiguration(
            commandName: "record",
            abstract: "Start a new game in the app, record a set number of frames, and save "
                + "the last.",
            discussion: "Without --at the game starts from the title menu, which opens on the "
                + "opening cart ride. The frames are stepped at 1/60 s each, so two runs "
                + "record the same game time and their screenshots compare."
        )
        @OptionGroup public var global: GlobalOptions
        @Option(parsing: .unconditional, help: ArgumentHelp("The agent socket.", valueName: "path"))
        public var socket: String?
        @Option(
            parsing: .unconditional,
            help: ArgumentHelp(
                "Start here instead of the cart ride, as 'game debug newgame --at' takes it.",
                valueName: "start"
            )
        )
        public var at: String?
        @Option(parsing: .unconditional, help: ArgumentHelp("Frames to record.", valueName: "n"))
        public var frames = 600
        @Option(
            parsing: .unconditional,
            help: ArgumentHelp(
                "Frames to step after the load, before the recording.",
                valueName: "n"
            )
        )
        public var warmUp = 60
        @Option(
            parsing: .unconditional,
            help: ArgumentHelp(
                "Player settings for this run, as 'game debug setting' takes them.",
                valueName: "id=value,..."
            )
        )
        public var set: String?
        @Option(
            parsing: .unconditional,
            help: ArgumentHelp(
                "The new folder for profile.sqlite and frame.png. Default: a new "
                    + ".logs/profile-record/ run folder.",
                valueName: "dir"
            )
        )
        public var out: String?
        @Option(
            parsing: .unconditional,
            help: ArgumentHelp(
                "The app to open. Default: the build of this checkout.",
                valueName: "path"
            )
        )
        public var app: String?
        @Option(
            parsing: .unconditional,
            help: ArgumentHelp("Seconds to wait for the app and for the load.", valueName: "s")
        )
        public var wait: Double = 600
        @Flag(help: "Keep the game window off the screen.")
        public var hidden = false
        @Flag(help: "Leave the app open after the recording.")
        public var keepOpen = false

        public init() {}

        public func validate() throws {
            try OptionCheck.range(frames, 1 ... 36000, "--frames")
            try OptionCheck.range(warmUp, 0 ... 36000, "--warm-up")
            if !(wait > 0) {
                throw ValidationError("--wait expects a positive number of seconds")
            }
        }
    }

    public struct Report: CLICommandArguments {
        public static let configuration = CommandConfiguration(
            commandName: "report",
            abstract: "The stages that took the most time, and the main quest stages passed."
        )
        @OptionGroup public var global: GlobalOptions
        @OptionGroup public var filter: ProfileFilterOptions
        @Argument(help: ArgumentHelp("The recording.", valueName: "profile.sqlite"))
        public var recording: String

        public init() {}
    }

    public struct Compare: CLICommandArguments {
        public static let configuration = CommandConfiguration(
            commandName: "compare",
            abstract: "How each stage's time changed from one recording to another."
        )
        @OptionGroup public var global: GlobalOptions
        @OptionGroup public var filter: ProfileFilterOptions
        @Argument(help: ArgumentHelp("The recording before the change.", valueName: "base.sqlite"))
        public var base: String
        @Argument(help: ArgumentHelp("The recording after the change.", valueName: "other.sqlite"))
        public var other: String

        public init() {}
    }
}
