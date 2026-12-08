// `profile`: read frame profile recordings the app wrote (docs/tools/frame-profiler.md).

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
        abstract: "Report on or compare frame profile recordings.",
        subcommands: [Report.self, Compare.self]
    )

    public init() {}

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
