// The script log files: which are open, and which line goes where. The rules are in
// docs/skyrim/scripting/papyrus-log.md.

public import Foundation
public import OpenSkyGameData

/// The three `[Papyrus]` INI options of the script log. All are off by default.
nonisolated public struct ScriptLogOptions: Equatable, Sendable {
    public var isLogging = false
    public var isTracing = false
    /// Stack lines name their source line.
    public var loadsLines = false
    var limits = ScriptLogLimits()

    public init() {}

    public init(isLogging: Bool, isTracing: Bool, loadsLines: Bool = false) {
        self.isLogging = isLogging
        self.isTracing = isTracing
        self.loadsLines = loadsLines
    }

    public init(ini: INISettings) {
        func isOn(_ key: String) -> Bool {
            ini.float(section: "Papyrus", key: key).map { $0.value != 0 } ?? false
        }
        isLogging = isOn("bEnableLogging")
        isTracing = isOn("bEnableTrace")
        loadsLines = isOn("bLoadDebugInformation")
        limits = ScriptLogLimits(ini: ini)
    }
}

/// The script budgets in milliseconds and the memory sizes in bytes, as the second and third
/// line of the main log name them (docs/skyrim/scripting/papyrus-log.md#the-main-log).
nonisolated struct ScriptLogLimits: Equatable, Sendable {
    var updateBudget = 1.2
    var extraBudget = 1.2
    var loadScreenBudget = 2000.0
    var smallestPage = 128
    var largestPage = 512
    var memory = 153_600

    init() {}

    init(ini: INISettings) {
        func value(_ key: String) -> Double? {
            ini.float(section: "Papyrus", key: key).map { Double($0.value) }
        }
        updateBudget = value("fUpdateBudgetMS") ?? updateBudget
        extraBudget = value("fExtraTaskletBudgetMS") ?? extraBudget
        loadScreenBudget = value("fPostLoadUpdateTimeMS") ?? loadScreenBudget
        func size(_ key: String) -> Int? {
            value(key).flatMap { Int(exactly: $0.rounded(.towardZero)) }
        }
        smallestPage = size("iMinMemoryPageSize") ?? smallestPage
        largestPage = size("iMaxMemoryPageSize") ?? largestPage
        memory = size("iMaxAllocatedMemoryBytes") ?? memory
    }

    var lines: [String] {
        func budget(_ value: Double) -> String {
            unsafe String(format: "%.6fms", value)
        }
        return [
            "Update budget: \(budget(updateBudget)) (Extra tasklet budget: \(budget(extraBudget)), "
                + "Load screen budget: \(budget(loadScreenBudget)))",
            "Memory page: \(smallestPage) (min) \(largestPage) (max) \(memory) (max total)"
        ]
    }
}

nonisolated public enum ScriptLogName: Hashable, Sendable {
    case main
    case user(String)
}

/// Where the lines go.
public protocol ScriptLogFiles: AnyObject {
    /// Moves the old files of `log` up by one and starts a new one with `line`.
    func begin(_ log: ScriptLogName, line: String)
    func append(_ line: String, to log: ScriptLogName)
    /// Returns when every line so far is written.
    func finish()
}

public final class ScriptLogBook {
    private struct UserLog {
        let name: String
        var hasFile = false
    }

    private static let closingLine = "Log closed"

    public let options: ScriptLogOptions
    private let files: (any ScriptLogFiles)?
    private let now: () -> Date
    private let calendar: Calendar
    private var userLogs: [String: UserLog] = [:]
    private var hasMainFile = false

    public init(
        options: ScriptLogOptions = ScriptLogOptions(),
        files: (any ScriptLogFiles)? = nil,
        now: @escaping () -> Date = { Date(timeIntervalSince1970: 0) },
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) {
        self.options = options
        self.files = files
        self.now = now
        self.calendar = calendar
    }

    // MARK: - Main log

    /// The game starts its main log before the main menu.
    public func start() {
        guard options.isLogging, !hasMainFile else { return }
        hasMainFile = true
        files?.begin(.main, line: stamped("Papyrus log opened (PC)"))
        for line in options.limits.lines {
            files?.append(stamped(line), to: .main)
        }
    }

    /// An error of the language or a native, which needs no tracing.
    func write(_ message: String) {
        guard options.isLogging else { return }
        start()
        files?.append(stamped(message), to: .main)
    }

    func trace(_ message: String) {
        guard options.isTracing else { return }
        write(message)
    }

    /// A normal exit of the game.
    public func finish() {
        closeUserLogs()
        if hasMainFile {
            files?.append(stamped(Self.closingLine), to: .main)
            hasMainFile = false
        }
        files?.finish()
    }

    // MARK: - User logs

    /// The open logs, for a save.
    var openUserLogs: [String] {
        userLogs.sorted { $0.key < $1.key }.map(\.value.name)
    }

    /// False for a name that is not allowed or already open.
    func openUserLog(_ name: String) -> Bool {
        let key = name.lowercased()
        guard Self.isValid(name), userLogs[key] == nil else { return false }
        userLogs[key] = UserLog(name: name)
        return true
    }

    func closeUserLog(_ name: String) {
        guard let log = userLogs.removeValue(forKey: name.lowercased()), log.hasFile else { return }
        files?.append(stamped(Self.closingLine), to: .user(log.name))
    }

    /// The return value of `TraceUser` for a severity from 0 to 2.
    func traceUser(_ name: String, _ text: String) -> Bool {
        let key = name.lowercased()
        guard options.isTracing, let log = userLogs[key] else { return false }
        guard options.isLogging else { return true }
        if !log.hasFile {
            userLogs[key]?.hasFile = true
            files?.begin(.user(log.name), line: stamped("\(log.name) log opened (PC)"))
        }
        files?.append(stamped(text), to: .user(log.name))
        return true
    }

    /// A load, a new game, and the main menu close every user log.
    public func closeUserLogs() {
        openUserLogs.forEach(closeUserLog)
    }

    /// Opens the logs a save holds, after closing the ones of the old session.
    func restoreUserLogs(_ names: [String]) {
        closeUserLogs()
        for name in names {
            _ = openUserLog(name)
        }
    }

    private static func isValid(_ name: String) -> Bool {
        name.unicodeScalars.allSatisfy { scalar in
            switch scalar {
            case "a" ... "z", "A" ... "Z", "0" ... "9", " ", "_": true
            default: false
            }
        }
    }

    private func stamped(_ line: String) -> String {
        "\(ScriptLogMessage.timeStamp(now(), calendar: calendar)) \(line)"
    }
}
