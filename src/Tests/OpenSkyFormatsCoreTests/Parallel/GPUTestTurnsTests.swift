// The time limit of a test that shares the GPU counts its own time, not its wait.

@testable import OpenSkyTagsTesting
import Testing

struct GPUTestTurnsTests {
    private struct Failure: Error {}

    @Test func aTestWaitsForATurnAndGetsItInOrder() async throws {
        let turns = GPUTestTurns(count: 1)
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        let (order, note) = AsyncStream.makeStream(of: Int.self)
        let first = Task {
            try await turns.withTurn {
                for await _ in gate {
                    break
                }
                note.yield(1)
            }
        }
        while await turns.isFree {
            await Task.yield()
        }
        let second = Task {
            try await turns.withTurn { note.yield(2) }
        }
        while await turns.waitingCount == 0 {
            await Task.yield()
        }
        open.yield()
        try await first.value
        try await second.value
        note.finish()
        var seen: [Int] = []
        for await number in order {
            seen.append(number)
        }
        #expect(seen == [1, 2])
        #expect(await turns.isFree)
    }

    @Test func aFailedTestGivesItsTurnBack() async {
        let turns = GPUTestTurns(count: 1)
        await #expect(throws: Failure.self) {
            try await turns.withTurn { throw Failure() }
        }
        #expect(await turns.isFree)
    }

    @Test func aTestThatHangsIsStoppedByName() async {
        let (names, stopped) = AsyncStream.makeStream(of: String.self)
        let limit = OwnTimeLimit(seconds: 0.01) { stopped.yield($0) }
        let name = await limit.run("Suite/hang()") {
            await names.first { _ in true }
        }
        #expect(name == "Suite/hang()")
        let quick = await OwnTimeLimit().run("Suite/quick()") { 5 }
        #expect(quick == 5)
    }

    @Test func onlyTheGPUTagTakesTurns() {
        let gpu: PlanSkipTrait = .unlessPlanSkips(.gpu)
        let slow: PlanSkipTrait = .unlessPlanSkips(.slow)
        #expect(gpu.takesTurn && gpu.isRecursive)
        #expect(!slow.takesTurn)
    }

    /// A suite passes its trait on to its tests, so one test can carry the trait twice.
    @Test func aTraitInsideItselfTakesOneTurn() async throws {
        let test = try #require(Test.current)
        let gpu: PlanSkipTrait = .unlessPlanSkips(.gpu)
        #expect(gpu.scopeProvider(for: test, testCase: Test.Case.current) != nil)
        #expect(gpu.scopeProvider(for: test, testCase: nil) == nil)
        try await confirmation { ran in
            try await gpu.provideScope(for: test, testCase: nil) {
                try await gpu.provideScope(for: test, testCase: nil) { ran() }
            }
        }
    }
}
