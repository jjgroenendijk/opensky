// `reference state|send|sync|follow|load|answer|shot|listen`: the Windows game through the
// OpenSkyBridge
// plugin, with no typed console keys (docs/opensky/tools/reference-game.md#the-bridge-plugin).

public import ArgumentParser

extension ReferenceArguments {
    public struct State: CLICommandArguments {
        public static let configuration = CommandConfiguration(
            commandName: "state",
            abstract: "Print the Windows game's state as the bridge reports it."
        )
        @OptionGroup public var global: GlobalOptions

        public init() {}
    }

    public struct Send: CLICommandArguments {
        public static let configuration = CommandConfiguration(
            commandName: "send",
            abstract: "Run console commands in the Windows game.",
            discussion: "Each argument is one command, such as 'set gamehour to 12'."
        )
        @OptionGroup public var global: GlobalOptions
        @Argument(help: "One console command per argument.")
        public var commands: [String]

        public init() {}

        public func validate() throws {
            guard !commands.isEmpty else { throw ValidationError("give at least one command") }
        }
    }

    public struct Sync: CLICommandArguments {
        public static let configuration = CommandConfiguration(
            commandName: "sync",
            abstract: "Put the Windows game at the running OpenSky's view.",
            discussion: "The same commands export-view writes, run through the bridge."
        )
        @OptionGroup public var global: GlobalOptions
        @OptionGroup public var game: GameOptions
        @OptionGroup public var batch: ReferenceBatchOptions

        public init() {}
    }

    public struct Follow: CLICommandArguments {
        public static let configuration = CommandConfiguration(
            commandName: "follow",
            abstract: "Put the running OpenSky at the Windows game's view."
        )
        @OptionGroup public var global: GlobalOptions
        @OptionGroup public var game: GameOptions

        public init() {}
    }

    public struct Load: CLICommandArguments {
        public static let configuration = CommandConfiguration(
            commandName: "load",
            abstract: "Load a save in the Windows game from its main menu.",
            discussion: "Give the file name in the prefix's Saves folder; no name loads the newest."
        )
        @OptionGroup public var global: GlobalOptions
        @Argument(help: "The save's file name, with or without .ess.")
        public var save: String?

        public init() {}
    }

    public struct NewGame: CLICommandArguments {
        public static let configuration = CommandConfiguration(
            commandName: "newgame",
            abstract: "Start a new game in the Windows game from its main menu.",
            discussion: "Waits for the main menu, then starts the opening as the menu's New does."
        )
        @OptionGroup public var global: GlobalOptions

        public init() {}
    }

    public struct Shot: CLICommandArguments {
        public static let configuration = CommandConfiguration(
            commandName: "shot",
            abstract: "Capture only the Windows game window as a PNG, without OpenSky.",
            discussion: """
            Writes .logs/reference-shot/<UTC time>/reference.png unless --out names a file.
            The image has the window size, 1280 x 720 by default, also on a Retina screen.
            """
        )
        @OptionGroup public var global: GlobalOptions
        @OptionGroup public var window: ReferenceWindowOptions
        @Option(
            parsing: .unconditional,
            help: ArgumentHelp("The PNG file to write.", valueName: "file")
        )
        public var out: String?

        public init() {}
    }

    public struct Listen: CLICommandArguments {
        public static let configuration = CommandConfiguration(
            commandName: "listen",
            abstract: "Record the Windows game's sound, without OpenSky, as a WAV file.",
            discussion: """
            Writes .logs/reference-listen/<UTC time>/reference.wav unless --out names a file.
            """
        )
        @OptionGroup public var global: GlobalOptions
        @Option(parsing: .unconditional, help: "How long to record, in seconds. Default: 10.")
        public var seconds = 10.0
        @Option(
            parsing: .unconditional,
            help: ArgumentHelp("The WAV file to write.", valueName: "file")
        )
        public var out: String?

        public init() {}

        public func validate() throws {
            guard (0.5 ... 600).contains(seconds) else {
                throw ValidationError("--seconds must be 0.5 to 600")
            }
        }
    }

    public struct Answer: CLICommandArguments {
        public static let configuration = CommandConfiguration(
            commandName: "answer",
            abstract: "Press a button of the message box open in the Windows game.",
            discussion: "reference state lists the box's text and buttons under dialog."
        )
        @OptionGroup public var global: GlobalOptions
        @Argument(help: "The button's index, from 0, or its text.")
        public var button: String

        public init() {}
    }
}
