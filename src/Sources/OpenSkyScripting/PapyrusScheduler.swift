// Deterministic fixed-step scheduling for latent native continuations.

import Foundation
public import OpenSkyScriptingInterface
public import OpenSkyWorldState

public final class PapyrusScheduler {
    /// Kept in the order the calls suspended.
    private struct Entry {
        var wake: Wake
        let call: SuspendedCall
    }

    /// Real-time wakes count whole ticks since enqueue rather than comparing
    /// accumulated seconds: `Double(n) * fixedStepSeconds` is computed in one
    /// rounding step, so `Utility.Wait(1.0)` at a 1/30 step wakes after exactly
    /// 30 ticks, where an accumulated `realSeconds` drifts past 31.
    private enum Wake: Equatable {
        case realSteps(startTick: Int, duration: Double, answer: PapyrusValue?)
        /// Counts `menuAwareTickCount`, which menu steps advance too.
        case menuAwareSteps(startTick: Int, duration: Double)
        /// Ends when the game day counter, in thousandths, reaches this.
        case gameDayThousandths(Int)
        case external(UInt64)
        /// The lock of an instance. `eventsAhead` of its queued events wait since longer.
        case lock(PapyrusObjectHandle, eventsAhead: Int)
    }

    public let runtime: PapyrusRuntime
    public let fixedStepSeconds: Double
    public let maximumGameHoursPerStep: Double

    /// Observation seam for the world runtime: called after every woken
    /// call resumes, before its outcome is routed, so the caller can retire
    /// per-instance bookkeeping and count resumes.
    public var onResume: ((SuspendedCall, PapyrusRunOutcome) -> Void)?

    /// How many queued events wait for the lock of an instance.
    var queuedEvents: ((PapyrusObjectHandle) -> Int)?

    public private(set) var tickCount = 0
    /// Fixed steps of world time plus fixed steps of menu time.
    public private(set) var menuAwareTickCount = 0
    private(set) var elapsedGameHours = 0.0
    /// Game days passed when `elapsedGameHours` was 0, so the counter cuts whole
    /// thousandths of the real day count.
    private var gameDayOrigin = 0.0
    public private(set) var pendingCount = 0

    private var lastGameSeconds: Double?
    private var entries: [Entry] = []
    private var terminal: [PapyrusRunOutcome] = []
    private var answers: [UInt64: PapyrusValue] = [:]

    public init(
        runtime: PapyrusRuntime,
        fixedStepSeconds: Double,
        maximumGameHoursPerStep: Double = 24
    ) {
        self.runtime = runtime
        self.fixedStepSeconds = max(0, fixedStepSeconds)
        self.maximumGameHoursPerStep = max(0, maximumGameHoursPerStep)
    }

    /// Drops the waiting calls in `ids`, so none of them resumes.
    public func cancel(_ ids: Set<UInt64>) {
        entries.removeAll { ids.contains($0.call.id) }
        pendingCount = entries.count
    }

    func schedule(_ outcome: PapyrusRunOutcome) {
        route(outcome)
    }

    /// Wakes the call waiting on `token` with `value` on the next tick. False
    /// when no call waits on it.
    @discardableResult
    public func answer(_ token: UInt64, returning value: PapyrusValue) -> Bool {
        guard entries.contains(where: { $0.wake == .external(token) }) else { return false }
        answers[token] = value
        return true
    }

    /// The waiting calls, oldest first.
    public var pendingCalls: [SuspendedCall] {
        entries.map(\.call)
    }

    /// What one waiting call waits for, with the time it still has to wait.
    public enum PendingWake: Equatable {
        case realSeconds(Double, answer: PapyrusValue?)
        case menuSeconds(Double)
        case gameHours(Double)
        /// An answer is set once the engine gave one and the call has not resumed yet.
        case external(UInt64, answer: PapyrusValue?)
    }

    /// The waiting calls with their waits, oldest first. A save reads this.
    var pendingWaits: [(call: SuspendedCall, wake: PendingWake)] {
        entries.map { entry in
            let wake: PendingWake = switch entry.wake {
            case let .realSteps(startTick, duration, answer):
                .realSeconds(
                    max(0, duration - Double(tickCount - startTick) * fixedStepSeconds),
                    answer: answer
                )
            case let .menuAwareSteps(startTick, duration):
                .menuSeconds(
                    max(0, duration - Double(menuAwareTickCount - startTick) * fixedStepSeconds)
                )
            case let .gameDayThousandths(due):
                .gameHours(max(0, Double(due) / 1000 - gameDays) * 24)
            case let .external(token):
                .external(token, answer: answers[token])
            case .lock:
                .realSeconds(0, answer: nil)
            }
            return (entry.call, wake)
        }
    }

    /// The game days passed, as the wait counter reads them.
    private var gameDays: Double {
        gameDayOrigin + elapsedGameHours / 24
    }

    /// Drops every waiting call, as a load does before it restores the saved ones.
    func cancelAll() {
        entries.removeAll()
        answers.removeAll()
        pendingCount = 0
    }

    /// The tokens calls wait on, oldest first.
    var waitingTokens: [UInt64] {
        entries.compactMap { entry in
            if case let .external(token) = entry.wake {
                token
            } else {
                nil
            }
        }
    }

    public func tick(gameClock: GameClock? = nil) -> [PapyrusRunOutcome] {
        tickCount += 1
        menuAwareTickCount += 1
        consumeGameTime(gameClock)
        wakeDueCalls()
        return drainTerminal()
    }

    /// One fixed step of menu time: only waits that count menu time move, and only
    /// they resume. A resumed call that waits again goes on in world time.
    public func tickMenu() -> [PapyrusRunOutcome] {
        menuAwareTickCount += 1
        wakeDueCalls {
            if case .menuAwareSteps = $0 {
                true
            } else {
                false
            }
        }
        return drainTerminal()
    }

    private func drainTerminal() -> [PapyrusRunOutcome] {
        let result = terminal
        terminal.removeAll(keepingCapacity: true)
        return result
    }

    private func route(_ outcome: PapyrusRunOutcome) {
        switch outcome {
        case let .suspended(call):
            enqueue(call)
        case .completed, .faulted:
            terminal.append(outcome)
        }
    }

    private func enqueue(_ call: SuspendedCall) {
        let wake: Wake = switch call.request {
        case let .realSeconds(seconds):
            .realSteps(startTick: tickCount, duration: max(0, seconds), answer: nil)
        case let .realSecondsAnswering(seconds, value):
            .realSteps(startTick: tickCount, duration: max(0, seconds), answer: value)
        case let .realSecondsWithMenus(seconds):
            .menuAwareSteps(startTick: menuAwareTickCount, duration: max(0, seconds))
        case let .gameHours(hours):
            .gameDayThousandths(
                PapyrusWaitRules.gameDayThousandths(days: gameDays + max(0, hours) / 24)
            )
        case let .external(token):
            .external(token)
        case let .lock(instance):
            .lock(instance, eventsAhead: queuedEvents?(instance) ?? 0)
        }
        entries.append(Entry(wake: wake, call: call))
        pendingCount = entries.count
    }

    private func consumeGameTime(_ gameClock: GameClock?) {
        guard let current = gameClock?.totalGameSeconds else { return }
        defer { lastGameSeconds = current }
        guard let previous = lastGameSeconds else {
            gameDayOrigin = current / GameClock.secondsPerDay - elapsedGameHours / 24
            return
        }
        let hours = (current - previous) / GameClock.secondsPerHour
        elapsedGameHours += min(max(0, hours), maximumGameHoursPerStep)
    }

    /// Resumes due calls oldest first while the step has instructions left. A call
    /// that is not reached keeps its place, and a call that yields goes to the back,
    /// so every busy loop gets a turn within a few steps.
    private func wakeDueCalls(where eligible: (Wake) -> Bool = { _ in true }) {
        while
            runtime.stepInstructionsLeft > 0,
            let index = entries.firstIndex(where: { eligible($0.wake) && isDue($0.wake) })
        {
            resume(entries.remove(at: index))
        }
        pendingCount = entries.count
    }

    private func resume(_ entry: Entry) {
        let outcome = entry.call.resume(returning: answer(for: entry.wake))
        onResume?(entry.call, outcome)
        route(outcome)
    }

    private func answer(for wake: Wake) -> PapyrusValue? {
        switch wake {
        case let .external(token): answers.removeValue(forKey: token)
        case let .realSteps(_, _, answer): answer
        case .menuAwareSteps, .gameDayThousandths, .lock: nil
        }
    }

    private func isDue(_ wake: Wake) -> Bool {
        switch wake {
        case let .external(token):
            answers[token] != nil
        case let .realSteps(startTick, duration, _):
            tickCount > startTick && Double(tickCount - startTick) * fixedStepSeconds >= duration
        case let .menuAwareSteps(startTick, duration):
            menuAwareTickCount > startTick
                && Double(menuAwareTickCount - startTick) * fixedStepSeconds >= duration
        case let .gameDayThousandths(due):
            PapyrusWaitRules.gameDayThousandths(days: gameDays) >= due
        case .lock:
            false
        }
    }
}

/// Calls that wait for the lock of an instance. They stand in line with the events that
/// wait for it (docs/skyrim/scripting/papyrus-threads.md#the-order-of-threads).
extension PapyrusScheduler {
    var hasLockWaits: Bool {
        entries.contains {
            if case .lock = $0.wake {
                true
            } else {
                false
            }
        }
    }

    /// One event that waited for the lock of `instance` has started.
    func noteEventStarted(on instance: PapyrusObjectHandle) {
        for index in entries.indices {
            if case let .lock(waited, ahead) = entries[index].wake, waited == instance {
                entries[index].wake = .lock(waited, eventsAhead: max(0, ahead - 1))
            }
        }
    }

    /// Resumes the call that waits longest for a free lock, of `instance` when it is given,
    /// and has no event ahead. False when there is none.
    func resumeLockWait(on instance: PapyrusObjectHandle? = nil) -> Bool {
        guard
            runtime.stepInstructionsLeft > 0,
            let index = entries.firstIndex(where: { entry in
                guard
                    case let .lock(waited, ahead) = entry.wake,
                    instance == nil || instance == waited,
                    ahead == 0 || queuedEvents?(waited) ?? 0 == 0
                else { return false }
                return runtime.isLocked?(waited, entry.call.continuation.interpreter) != true
            })
        else { return false }
        resume(entries.remove(at: index))
        pendingCount = entries.count
        return true
    }
}
