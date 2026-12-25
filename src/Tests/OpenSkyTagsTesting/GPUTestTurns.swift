import Dispatch
import Foundation
public import Testing

/// Turns a test off when the plan skips its tag. A `.gpu` test also takes a turn, so its time
/// limit does not count the wait for the other tests that share the GPU.
public struct PlanSkipTrait: TestTrait, SuiteTrait, TestScoping {
    let condition: ConditionTrait
    let takesTurn: Bool

    /// A test in a suite with the same trait holds its turn already.
    @TaskLocal private static var holdsTurn = false

    public var isRecursive: Bool {
        true
    }

    public func prepare(for test: Test) async throws {
        try await condition.prepare(for: test)
    }

    public func scopeProvider(for _: Test, testCase: Test.Case?) -> PlanSkipTrait? {
        takesTurn && testCase != nil ? self : nil
    }

    public func provideScope(
        for test: Test, testCase _: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        guard !Self.holdsTurn else {
            try await function()
            return
        }
        try await GPUTestTurns.shared.withTurn {
            try await Self.$holdsTurn.withValue(true) {
                try await OwnTimeLimit().run("\(test.sourceLocation.fileID) \(test.name)") {
                    try await function()
                }
            }
        }
    }
}

/// Lets a limited number of tests run at once, in the order they asked.
actor GPUTestTurns {
    /// Twice the cores: some tests that hold a turn only wait for the main actor.
    static let shared = GPUTestTurns(count: 2 * ProcessInfo.processInfo.activeProcessorCount)

    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(count: Int) {
        free = count
    }

    var isFree: Bool {
        free > 0
    }

    var waitingCount: Int {
        waiting.count
    }

    nonisolated func withTurn(_ body: @Sendable () async throws -> Void) async throws {
        await take()
        do {
            try await body()
        } catch {
            await giveBack()
            throw error
        }
        await giveBack()
    }

    private func take() async {
        guard free == 0 else {
            free -= 1
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    private func giveBack() {
        guard !waiting.isEmpty else {
            free += 1
            return
        }
        waiting.removeFirst().resume()
    }
}

/// Stops the test host, with the name of the test, when a body runs too long. The alarm runs on
/// a thread of its own, so a test that blocks the main thread cannot hold it up.
struct OwnTimeLimit {
    var seconds: Double = 600
    var stop: @Sendable (String) -> Void = {
        fatalError("[ERROR] this test ran past its own time limit: \($0)")
    }

    func run<Value>(_ name: String, _ body: () async throws -> Value) async rethrows -> Value {
        let stop = stop
        let alarm = DispatchWorkItem { stop(name) }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(
            deadline: .now() + seconds, execute: alarm
        )
        defer { alarm.cancel() }
        return try await body()
    }
}
