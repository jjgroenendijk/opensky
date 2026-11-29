// The developer console: word splitting, where a line goes, the classic commands,
// and lines that run in the app, wait for frames, or run openskycli.

import Foundation
import OpenSkyAgentControl
import Testing

struct ConsoleWordsTests {
    @Test func quotesKeepSpacesInsideOneWord() throws {
        #expect(try ConsoleWords.split(#"debug teleport --cell "Riverwood Inn""#)
            == ["debug", "teleport", "--cell", "Riverwood Inn"])
        #expect(try ConsoleWords.split("  a  'b c'  ") == ["a", "b c"])
        #expect(try ConsoleWords.split(#"say \"hi\""#) == ["say", "\"hi\""])
        #expect(try ConsoleWords.split(#"x """#) == ["x", ""])
    }

    @Test func anOpenQuoteIsAnError() {
        #expect(throws: AgentFailure.self) { try ConsoleWords.split(#"coc "Riverwood"#) }
    }

    @Test func joinSplitsBackToTheSameWords() throws {
        let words = ["coc", "Riverwood Inn", #"a"b"#, ""]
        #expect(try ConsoleWords.split(ConsoleWords.join(words)) == words)
    }
}

struct ConsoleRouteTests {
    @Test func gameWordsRunInTheAppWithOrWithoutAPrefix() {
        #expect(ConsoleRoute.of(["state", "player"]) == .game(["state", "player"]))
        #expect(ConsoleRoute.of(["game", "state", "player"]) == .game(["state", "player"]))
        #expect(ConsoleRoute.of(["openskycli", "game", "status"]) == .game(["status"]))
    }

    @Test func otherWordsRunTheCLI() {
        #expect(ConsoleRoute.of(["record", "WEAP"]) == .cli(["record", "WEAP"]))
        #expect(ConsoleRoute.of(["openskycli", "status"]) == .cli(["status"]))
    }

    @Test func consoleWordsStayInTheConsole() {
        #expect(ConsoleRoute.of(["clear"]) == .clear)
        #expect(ConsoleRoute.of(["history"]) == .history)
        #expect(ConsoleRoute.of(["help", "state"]) == .help(["state"]))
    }

    @Test func classicCommandsTurnIntoDebugCommands() {
        #expect(ConsoleRoute.of(["coc", "Riverwood"])
            == .game(["debug", "teleport", "--cell", "Riverwood"]))
        #expect(ConsoleRoute.of(["COW", "Tamriel", "5", "-3"]) == .game([
            "debug", "teleport", "--worldspace", "Tamriel", "--x", "5", "--y", "-3"
        ]))
        #expect(ConsoleRoute.of(["player.additem", "IronSword", "2"])
            == .game(["debug", "item", "IronSword", "--count", "2", "--ref", "player"]))
        #expect(ConsoleRoute.of(["player.removeitem", "IronSword"])
            == .game(["debug", "item", "IronSword", "--count", "-1", "--ref", "player"]))
        #expect(ConsoleRoute.of(["player.modav", "Health", "-10"])
            == .game(["debug", "av", "Health", "--mod", "-10", "--ref", "player"]))
        #expect(ConsoleRoute.of(["setstage", "MQ101", "10"])
            == .game(["debug", "quest", "MQ101", "10"]))
        #expect(ConsoleRoute.of(["set", "gamehour", "to", "13"]) == .game(["debug", "time", "13"]))
        #expect(ConsoleRoute.of(["showracemenu"]) == .game(["debug", "racemenu"]))
        #expect(ConsoleRoute.of(["qqq"]) == .game(["quit"]))
    }

    @Test func aClassicCommandWithoutAReferenceActsOnTheTarget() {
        #expect(ConsoleRoute.of(["kill"]) == .game(["debug", "kill", "target"]))
        #expect(ConsoleRoute.of(["0001A675.kill"]) == .game(["debug", "kill", "0001A675"]))
        #expect(ConsoleRoute.of(["additem", "Gold001", "5"])
            == .game(["debug", "item", "Gold001", "--count", "5", "--ref", "target"]))
    }

    @Test func aClassicCommandOpenSkyLacksIsRefused() {
        #expect(ConsoleRoute.of(["tgm"]) == .refused("tgm is not built in OpenSky yet"))
        #expect(ConsoleRoute.of(["coc"]) == .refused("usage: coc <cell>"))
        #expect(ConsoleRoute.of(["set", "timescale", "to", "5"])
            == .refused("set: only gamehour can be set yet"))
    }
}

@MainActor
struct GameConsoleTests {
    private let world = FakeAgentWorld()
    private let router: AgentCommandRouter
    private let console: GameConsole
    private let cli = FakeCLI()

    init() {
        let world = world
        router = AgentCommandRouter(world: { world })
        console = GameConsole(router: router)
        router.console = console
        console.cli = cli
    }

    private func texts() -> [String] {
        console.entries.map(\.text)
    }

    @Test func aGameLineEchoesAndPrintsItsResult() throws {
        let id = console.submit("state player", now: 0)
        let result = try #require(console.result(of: id))
        #expect(result.ok)
        #expect(result.lines == ["position: 1, 2, 3"])
        #expect(texts() == ["> state player", "position: 1, 2, 3"])
        #expect(console.entries.map(\.kind) == [.input, .output])
        #expect(console.history == ["state player"])
    }

    @Test func aFailurePrintsItsCodeAndMessage() throws {
        let id = console.submit("state quest", now: 0)
        let result = try #require(console.result(of: id))
        #expect(!result.ok)
        #expect(console.entries.last?.kind == .error)
    }

    @Test func aSteppedLineFinishesWhenItsFramesAreDrawn() throws {
        let id = console.submit("time step 2", now: 0)
        #expect(console.result(of: id) == nil)
        #expect(console.isBusy)
        world.drawFrame()
        console.poll(now: 0)
        #expect(console.result(of: id) == nil)
        world.drawFrame()
        console.poll(now: 0)
        let result = try #require(console.result(of: id))
        #expect(result.ok)
        #expect(!console.isBusy)
    }

    @Test func aLineWaitsForTheOneBeforeIt() {
        let first = console.submit("time step", now: 0)
        let second = console.submit("status", now: 0)
        #expect(console.result(of: second) == nil)
        world.drawFrame()
        console.poll(now: 0)
        #expect(console.result(of: first) != nil)
        #expect(console.result(of: second) != nil)
    }

    @Test func aCLILineStreamsItsOutputAndReportsAFailedExit() throws {
        let id = console.submit("record WEAP", now: 0)
        #expect(cli.started == [["record", "WEAP"]])
        #expect(cli.dataRoots == ["/data"])
        cli.job.steps = [
            ConsoleCLIStep(lines: ["first"], exitCode: nil),
            ConsoleCLIStep(lines: ["second"], exitCode: 2)
        ]
        console.poll(now: 0)
        #expect(console.result(of: id) == nil)
        console.poll(now: 0)
        let result = try #require(console.result(of: id))
        #expect(!result.ok)
        #expect(result.lines == ["first", "second", "openskycli exited with code 2"])
    }

    @Test func cancellingStopsTheRunningCLILine() throws {
        let id = console.submit("benchmark", now: 0)
        #expect(cli.started.isEmpty, "a bare game command name stays a game command")
        _ = console.result(of: id)
        let cliLine = console.submit("openskycli benchmark", now: 0)
        console.cancelRunning()
        #expect(cli.job.cancelled)
        #expect(try #require(console.result(of: cliLine)).ok == false)
    }

    @Test func clearEmptiesTheOutputAndHistoryListsTheLines() {
        console.submit("status", now: 0)
        console.submit("clear", now: 0)
        #expect(console.entries.isEmpty)
        console.submit("history", now: 0)
        #expect(texts() == ["> history", "1  status", "2  clear", "3  history"])
    }

    @Test func tabOffersTheCommandsAPrefixCanBecome() {
        #expect(console.completions(for: "state pl") == ["state player"])
        #expect(console.completions(for: "co").contains("coc"))
        #expect(console.completions(for: "co").contains("console run"))
    }

    @Test func theSocketRunsALineThroughTheConsole() throws {
        let handling = router.handle(
            AgentRequest(command: "console.run", args: ["line": "state player"]), now: 0
        )
        guard case let .waiting(wait) = handling else {
            Issue.record("console.run should wait for the line")
            return
        }
        let finish = try #require(wait.poll(0).finish)
        #expect(try finish.get() == ["ok": true, "lines": ["position: 1, 2, 3"]])
        #expect(texts().first == "> state player")
    }

    @Test func theSocketShowsAndReadsTheConsole() {
        var shown: [Bool] = []
        console.onShownChange = { shown.append($0) }
        _ = router.handle(AgentRequest(command: "console.open"), now: 0)
        #expect(console.isShown)
        _ = router.handle(AgentRequest(command: "console.close"), now: 0)
        #expect(shown == [true, false])
        console.submit("status", now: 0)
        guard
            case let .done(.success(state)) = router.handle(
                AgentRequest(command: "state.console", args: ["limit": 1]), now: 0
            ),
            case let .object(fields) = state
        else {
            Issue.record("state.console should answer at once")
            return
        }
        #expect(fields["history"] == ["status"])
        #expect(fields["shown"] == false)
    }

    @Test func toggleShowsAndHidesTheWindow() {
        var shown: [Bool] = []
        console.onShownChange = { shown.append($0) }
        console.toggle()
        console.toggle()
        #expect(shown == [true, false])
    }

    @Test func aNoteAddsALineAndClearRemovesIt() {
        console.note("3 matches")
        #expect(texts() == ["3 matches"])
        console.clear()
        #expect(console.entries.isEmpty)
    }

    @Test func helpListsTheKindsOfLineAndAGameCommandsOptions() {
        console.submit("help", now: 0)
        #expect(texts().contains("Three kinds of line run here:"))
        console.clear()
        console.submit("help state player", now: 0)
        #expect(texts().count > 2)
        console.clear()
        console.submit("help record", now: 0)
        #expect(texts().last == "type: openskycli help record")
    }

    @Test func theCoordinatorRunsTypedLinesWhileTheSocketIsOff() {
        let coordinator = AgentControlCoordinator(
            socketPath: "/tmp/opensky-agent-unused.sock", world: { [world] in world }
        )
        let cli = FakeCLI()
        coordinator.console.cli = cli
        coordinator.submitConsoleLine("record WEAP")
        #expect(cli.started == [["record", "WEAP"]])
        cli.job.steps = [ConsoleCLIStep(lines: ["IronSword"], exitCode: 0)]
        coordinator.pollConsole()
        #expect(!coordinator.console.isBusy)
        #expect(coordinator.console.entries.map(\.text).contains("IronSword"))
    }

    @Test func aConsoleLineCannotRunAConsoleLine() throws {
        let id = console.submit("console run status", now: 0)
        #expect(try #require(console.result(of: id)).ok == false)
    }
}

@MainActor
final class FakeCLI: ConsoleCLIRunning {
    final class Job: ConsoleCLIJob {
        var steps: [ConsoleCLIStep] = []
        var cancelled = false

        func poll() -> ConsoleCLIStep {
            steps.isEmpty ? ConsoleCLIStep(lines: [], exitCode: nil) : steps.removeFirst()
        }

        func cancel() {
            cancelled = true
        }
    }

    var started: [[String]] = []
    var dataRoots: [String?] = []
    let job = Job()

    func start(_ arguments: [String], dataRoot: String?) throws(AgentFailure) -> any ConsoleCLIJob {
        started.append(arguments)
        dataRoots.append(dataRoot)
        return job
    }
}
