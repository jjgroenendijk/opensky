// Which line goes to which script log file (docs/skyrim/scripting/papyrus-log.md).

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import OpenSkyWorldState
import Testing

@MainActor
private final class MemoryLogFiles: ScriptLogFiles {
    /// Every file, newest last.
    var files: [(log: ScriptLogName, lines: [String])] = []
    var isFinished = false

    func begin(_ log: ScriptLogName, line: String) {
        files.append((log, [line]))
    }

    func append(_ line: String, to log: ScriptLogName) {
        files.lastIndex { $0.log == log }.map { files[$0].lines.append(line) }
    }

    func finish() {
        isFinished = true
    }

    /// The lines of the newest file of `log`, without their time stamps.
    func lines(_ log: ScriptLogName) -> [String]? {
        files.last { $0.log == log }?.lines.map { String($0.dropFirst(26)) }
    }
}

@MainActor
struct ScriptLogBookTests {
    private static let opening = [
        "Papyrus log opened (PC)",
        "Update budget: 1.200000ms (Extra tasklet budget: 1.200000ms, "
            + "Load screen budget: 2000.000000ms)",
        "Memory page: 128 (min) 512 (max) 153600 (max total)"
    ]

    private let files = MemoryLogFiles()

    private func book(isLogging: Bool = true, isTracing: Bool = true) -> ScriptLogBook {
        ScriptLogBook(
            options: ScriptLogOptions(isLogging: isLogging, isTracing: isTracing), files: files
        )
    }

    @Test func aUserLogMakesItsFileAtTheFirstTracedLine() {
        let book = book()
        #expect(book.openUserLog("Quests"))
        #expect(files.files.isEmpty)
        #expect(book.traceUser("quests", "stage 10"))
        book.closeUserLog("QUESTS")
        #expect(files.lines(.user("Quests")) == [
            "Quests log opened (PC)", "stage 10", "Log closed"
        ])
    }

    @Test func aLogWithNoTracedLineMakesNoFile() {
        let book = book()
        #expect(book.openUserLog("Quests"))
        book.closeUserLog("Quests")
        #expect(files.files.isEmpty)
    }

    @Test func eachNewOpenStartsANewFile() {
        let book = book()
        for _ in 0 ..< 2 {
            #expect(book.openUserLog("Quests"))
            #expect(book.traceUser("Quests", "line"))
            book.closeUserLog("Quests")
        }
        #expect(files.files.count == 2)
    }

    @Test(arguments: [("a b_9", true), ("", true), ("a.b", false), ("../x", false), ("é", false)])
    func onlyPlainNamesOpen(name: String, opens: Bool) {
        let book = book()
        #expect(book.openUserLog(name) == opens)
        #expect(!book.openUserLog(name))
    }

    @Test func theOptionsDecideTheReturnValueAndTheFile() {
        let noLogging = book(isLogging: false)
        #expect(noLogging.openUserLog("Quests"))
        #expect(noLogging.traceUser("Quests", "line"))
        #expect(!noLogging.traceUser("Other", "line"))
        let noTracing = book(isTracing: false)
        #expect(noTracing.openUserLog("Quests"))
        #expect(!noTracing.traceUser("Quests", "line"))
        noTracing.trace("text")
        #expect(files.files.isEmpty)
        noTracing.write("error: text")
        #expect(files.lines(.main) == Self.opening + ["error: text"])
    }

    @Test func aLoadOpensTheSavedLogsAgain() {
        let book = book()
        _ = book.openUserLog("Old")
        _ = book.traceUser("Old", "line")
        book.restoreUserLogs(["Beta", "Alpha"])
        #expect(files.lines(.user("Old"))?.last == "Log closed")
        #expect(book.openUserLogs == ["Alpha", "Beta"])
        #expect(!book.openUserLog("Alpha"))
        #expect(book.traceUser("Alpha", "line"))
    }

    @Test func theMainLogClosesAtTheEndOfTheGame() {
        let book = book()
        book.start()
        book.start()
        book.closeUserLogs()
        book.finish()
        #expect(files.lines(.main) == Self.opening + ["Log closed"])
        #expect(files.isFinished)
        self.book(isLogging: false).start()
        #expect(files.files.count == 1)
    }

    @Test func theOptionsComeFromTheINI() {
        let text = "[Papyrus]\nbEnableLogging=1\nbEnableTrace=0\n"
        let options = ScriptLogOptions(ini: INISettings(sources: [INISettingsSource(
            name: "Skyrim.ini", file: INIFile(data: Data(text.utf8))
        )]))
        #expect(options == ScriptLogOptions(isLogging: true, isTracing: false))
    }

    @Test func theFirstLinesNameTheBudgetsOfTheINI() {
        let text = "[Papyrus]\nfPostLoadUpdateTimeMS=500.0\nfUpdateBudgetMS=2.4\n"
        let limits = ScriptLogLimits(ini: INISettings(sources: [INISettingsSource(
            name: "Skyrim.ini", file: INIFile(data: Data(text.utf8))
        )]))
        #expect(limits.lines.first == "Update budget: 2.400000ms (Extra tasklet budget: "
            + "1.200000ms, Load screen budget: 500.000000ms)")
    }

    @Test func aScriptErrorWritesItsStack() throws {
        let run = PexFixture.runtimeFunction(
            returnType: "None",
            instructions: [
                PapyrusTestSupport.instruction(
                    .callStatic, .identifier("Debug"), .identifier("TraceStack"),
                    .identifier("::NoneVar"), .integer(2), .string("look"), .integer(1)
                ),
                PapyrusTestSupport.instruction(
                    .callStatic, .identifier("Debug"), .identifier("Trace"),
                    .identifier("::NoneVar"), .integer(2), .string("look"), .integer(-1)
                )
            ]
        )
        let script = PexFixture.runtimeObject(
            name: "Tracer", states: [PapyrusTestSupport.state(functions: [("Run", run)])]
        )
        let book = book()
        let (runtime, handle) = PapyrusTestSupport.runtime(
            objects: [script],
            nativeDispatch: PapyrusNativeFunctions.standardRegistry(
                context: PapyrusNativeContext(logBook: book)
            )
        )
        runtime.scriptLog.book = book
        _ = runtime.invoke("Run", on: handle)
        let file = try #require(runtime.sources["tracer"]?.file)
        let caller = "\n\t[Tracer <>].Tracer.Run() - \"\(file)\" Line ?"
        #expect(files.lines(.main) == Self.opening + [
            "warning: look\nstack:\n\t<unknown self>.Debug.TraceStack() - \"<native>\" Line ?"
                + caller,
            "error: Trace error severity is out of range: 4294967295\nstack:"
                + "\n\t<unknown self>.Debug.Trace() - \"<native>\" Line ?" + caller
        ])
    }
}

struct ScriptLogMessageTests {
    @Test(arguments: [
        (0, "[12/22/2026 - 12:00:00AM]"), (54245, "[12/22/2026 - 03:04:05PM]"),
        (43200, "[12/22/2026 - 12:00:00PM]")
    ])
    func theTimeStampUsesA12HourClock(seconds: Double, text: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22)))
        #expect(ScriptLogMessage.timeStamp(day + seconds, calendar: calendar) == text)
    }

    @Test(arguments: [ScriptLogSeverity.info, .warning, .error])
    func aLongTextLeavesNoRoomForTheStack(severity: ScriptLogSeverity) {
        let text = ScriptLogMessage.text(
            severity, String(repeating: "a", count: 2000), stack: ["line"]
        )
        #expect(text.count == 1022)
        #expect(text.hasSuffix("a\nstack:\n\t\n\t<truncated stack>"))
    }

    @Test func aStackLineIsAddedOnlyWhole() {
        let long = String(repeating: "b", count: 600)
        let text = ScriptLogMessage.text(.error, "text", stack: ["first", long, long, "last"])
        #expect(text == "error: text\nstack:\n\tfirst\n\t\(long)\n\t\n\t<truncated stack>")
    }

    @Test func anEmptyStackSaysSo() {
        #expect(ScriptLogMessage.text(.info, "text", stack: [])
            == "info: text\nstack:\n\t<empty stack>")
    }

    @Test func anErrorAboutAnObjectCutsItsText() {
        let long = String(repeating: "c", count: 90)
        #expect(ScriptLogMessage.objectError(long, object: nil)
            == "None: " + String(repeating: "c", count: 79) + ".")
    }
}
