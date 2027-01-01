// Timers for `RegisterForUpdate` and friends, firing `OnUpdate` / `OnUpdateGameTime`. A
// peer of `PapyrusScheduler` on the same fixed step. Each object holds one timer per family
// (real or game time), and the first registration decides whether it repeats. A due timer
// fires at most once per step and a repeating one re-anchors to now, so a 24-hour jump
// cannot burst-fire. See docs/skyrim/scripting/papyrus-timers.md.

import Foundation
import OpenSkyFormatsESM
public import OpenSkyScriptingInterface
public import OpenSkyWorldState

/// The timer table itself: slots keyed by instance, plus the clock anchors.
nonisolated public struct PapyrusUpdateTimerRegistry: Sendable {
    /// When one armed slot is due, in the arithmetic of its family.
    fileprivate enum Wake: Equatable {
        case realSteps(startTick: Int, duration: Double)
        case gameHours(deadline: Double)
    }

    private struct Entry: Equatable {
        let interval: Double
        var wake: Wake
        let order: UInt64
    }

    /// One due slot, in registration order among slots due the same step.
    public struct Firing: Equatable, Sendable {
        public let key: PapyrusInstanceKey
        public let slot: PapyrusUpdateTimerSlot
    }

    /// Same forward cap as `PapyrusScheduler.maximumGameHoursPerStep`: one
    /// step's game-time contribution never exceeds a day, so a console scrub
    /// cannot flush every game-time timer through years at once.
    public let maximumGameHoursPerStep: Double

    public private(set) var tickCount = 0
    public private(set) var elapsedGameHours = 0.0
    private var lastGameSeconds: Double?
    private var nextOrder: UInt64 = 0
    private var entries: [PapyrusInstanceKey: [PapyrusUpdateTimerSlot: Entry]] = [:]
    /// The earliest wake of each clock. It may be early, never late, so a step before
    /// it can skip the scan. Nil means the next step scans and finds it again.
    private var earliestWake: EarliestWake?

    public init(maximumGameHoursPerStep: Double = 24) {
        self.maximumGameHoursPerStep = max(0, maximumGameHoursPerStep)
    }

    /// Whether a script of `reference` waits for an update.
    func hasTimer(of reference: ReferenceKey) -> Bool {
        entries.contains { $0.key.reference == reference && !$0.value.isEmpty }
    }

    var pendingCount: Int {
        entries.values.reduce(0) { $0 + $1.count }
    }

    /// Arms `slot` on `key`. A running timer of the same family keeps its kind and its
    /// place in the firing order; only its interval and next time change.
    public mutating func register(
        key: PapyrusInstanceKey,
        slot: PapyrusUpdateTimerSlot,
        interval: Double
    ) {
        let clamped = slot.family == .real
            ? PapyrusWaitRules.updateIntervalSeconds(interval)
            : PapyrusWaitRules.updateIntervalGameHours(interval)
        let running = runningSlot(key: key, family: slot.family)
        arm(key: key, slot: running ?? slot, interval: clamped, delay: clamped)
    }

    /// The slot of `family` that is armed on `key`, or nil.
    func runningSlot(
        key: PapyrusInstanceKey,
        family: PapyrusUpdateTimerFamily
    ) -> PapyrusUpdateTimerSlot? {
        guard let slots = entries[key] else { return nil }
        return PapyrusUpdateTimerSlot.allCases.first {
            $0.family == family && slots[$0] != nil
        }
    }

    /// Re-arms a restored slot with its saved remaining delay, anchored to
    /// the current tick and game-hour counters. It replaces a timer of the same family.
    public mutating func restore(
        key: PapyrusInstanceKey,
        slot: PapyrusUpdateTimerSlot,
        interval: Double,
        remaining: Double
    ) {
        unregister(key: key, family: slot.family)
        arm(
            key: key,
            slot: slot,
            interval: Self.clamp(interval),
            delay: Self.clamp(remaining)
        )
    }

    /// Clears `family`'s timer on `key`, repeating or single, and leaves the other
    /// family untouched.
    public mutating func unregister(
        key: PapyrusInstanceKey,
        family: PapyrusUpdateTimerFamily
    ) {
        guard var slots = entries[key] else { return }
        for slot in PapyrusUpdateTimerSlot.allCases where slot.family == family {
            slots[slot] = nil
        }
        entries[key] = slots.isEmpty ? nil : slots
        earliestWake = nil
    }

    /// Drops every slot `key` holds; called when the instance is retired.
    public mutating func removeAll(for key: PapyrusInstanceKey) {
        guard entries.removeValue(forKey: key) != nil else { return }
        earliestWake = nil
    }

    /// Gives the slots of `old` to `new`, with their times and their order.
    mutating func move(_ old: PapyrusInstanceKey, to new: PapyrusInstanceKey) {
        guard let slots = entries.removeValue(forKey: old) else { return }
        entries[new] = slots
    }

    /// Advances one fixed step and returns the slots that came due, ordered
    /// by registration order. Each due slot appears exactly once: a repeating
    /// slot re-anchors to now plus its interval, a single-shot clears.
    public mutating func advanceStep(
        stepSeconds: Double,
        gameClock: GameClock?
    ) -> [Firing] {
        tickCount += 1
        consumeGameTime(gameClock)
        if
            let earliestWake, earliestWake.isAfter(
                tick: tickCount, gameHours: elapsedGameHours, stepSeconds: stepSeconds
            )
        {
            return []
        }
        let due = dueEntries(stepSeconds: stepSeconds)
        for (_, firing) in due {
            settle(firing)
        }
        earliestWake = findEarliestWake(stepSeconds: stepSeconds)
        return due.sorted { $0.order < $1.order }.map(\.firing)
    }

    /// Persistable view of every slot whose instance is in `keys`, sorted by
    /// instance key then slot raw value for deterministic save output.
    public func states(
        for keys: Set<PapyrusInstanceKey>,
        stepSeconds: Double
    ) -> [PapyrusTimerState] {
        entries.keys.filter(keys.contains).sorted().flatMap { key in
            (entries[key] ?? [:])
                .sorted { $0.key.rawValue < $1.key.rawValue }
                .map { slot, entry in
                    PapyrusTimerState(
                        key: key,
                        slot: slot,
                        interval: entry.interval,
                        remaining: remaining(entry.wake, stepSeconds: stepSeconds)
                    )
                }
        }
    }

    private static func clamp(_ value: Double) -> Double {
        value.isFinite && value > 0 ? value : 0
    }

    private mutating func arm(
        key: PapyrusInstanceKey,
        slot: PapyrusUpdateTimerSlot,
        interval: Double,
        delay: Double
    ) {
        let wake: Wake = switch slot.family {
        case .real:
            .realSteps(startTick: tickCount, duration: delay)
        case .gameTime:
            .gameHours(deadline: elapsedGameHours + delay)
        }
        let order = entries[key]?[slot]?.order ?? nextOrder
        entries[key, default: [:]][slot] = Entry(interval: interval, wake: wake, order: order)
        nextOrder &+= 1
        earliestWake = earliestWake.map { $0.including(wake) }
    }

    private func findEarliestWake(stepSeconds: Double) -> EarliestWake {
        var earliest = EarliestWake(stepSeconds: stepSeconds)
        for slots in entries.values {
            for entry in slots.values {
                earliest = earliest.including(entry.wake)
            }
        }
        return earliest
    }

    /// Same sampling policy as `PapyrusScheduler.consumeGameTime`: the first
    /// sample only anchors, a backward jump contributes zero and re-anchors,
    /// and one step's forward contribution is capped.
    private mutating func consumeGameTime(_ gameClock: GameClock?) {
        guard let current = gameClock?.totalGameSeconds else { return }
        defer { lastGameSeconds = current }
        guard let previous = lastGameSeconds else { return }
        let hours = (current - previous) / GameClock.secondsPerHour
        elapsedGameHours += min(max(0, hours), maximumGameHoursPerStep)
    }

    private func dueEntries(
        stepSeconds: Double
    ) -> [(order: UInt64, firing: Firing)] {
        var due: [(order: UInt64, firing: Firing)] = []
        for (key, slots) in entries {
            for (slot, entry) in slots
                where isDue(entry.wake, stepSeconds: stepSeconds)
            {
                due.append((entry.order, Firing(key: key, slot: slot)))
            }
        }
        return due
    }

    private mutating func settle(_ firing: Firing) {
        guard var slots = entries[firing.key] else { return }
        if firing.slot.isRepeating, let fired = slots[firing.slot] {
            let wake: Wake = switch firing.slot.family {
            case .real:
                .realSteps(startTick: tickCount, duration: fired.interval)
            case .gameTime:
                .gameHours(deadline: elapsedGameHours + fired.interval)
            }
            slots[firing.slot] = Entry(
                interval: fired.interval, wake: wake, order: fired.order
            )
        } else {
            slots[firing.slot] = nil
        }
        entries[firing.key] = slots.isEmpty ? nil : slots
    }

    private func isDue(_ wake: Wake, stepSeconds: Double) -> Bool {
        switch wake {
        case let .realSteps(startTick, duration):
            Double(tickCount - startTick) * stepSeconds >= duration
        case let .gameHours(deadline):
            elapsedGameHours >= deadline
        }
    }

    private func remaining(_ wake: Wake, stepSeconds: Double) -> Double {
        switch wake {
        case let .realSteps(startTick, duration):
            max(0, duration - Double(tickCount - startTick) * stepSeconds)
        case let .gameHours(deadline):
            max(0, deadline - elapsedGameHours)
        }
    }
}

extension PapyrusWorldRuntime.Timers {
    /// Arms the timer of the object behind `handle`, which all its scripts share.
    /// An opaque (non-scripted) handle has no instance to deliver `OnUpdate`
    /// to, so the call is a no-op; the native still returns None either way,
    /// matching a registration the engine accepted but can never deliver.
    @discardableResult
    public func registerUpdateTimer(
        handle: PapyrusObjectHandle,
        slot: PapyrusUpdateTimerSlot,
        interval: Double
    ) -> Bool {
        guard let key = world.keysByHandle[handle] else { return false }
        let holder = scripts(sharingTimersWith: key).first {
            world.updateTimers.runningSlot(key: $0, family: slot.family) != nil
        }
        world.updateTimers.register(key: holder ?? key, slot: slot, interval: interval)
        return true
    }

    /// Clears `family`'s timer on the object behind `handle`, whichever of its scripts
    /// registered it.
    @discardableResult
    public func unregisterUpdateTimers(
        handle: PapyrusObjectHandle,
        family: PapyrusUpdateTimerFamily
    ) -> Bool {
        guard let key = world.keysByHandle[handle] else { return false }
        for script in scripts(sharingTimersWith: key) {
            world.updateTimers.unregister(key: script, family: family)
        }
        return true
    }

    /// Advances the timer table one fixed step and enqueues one event per due
    /// slot — never dispatched inline, so a handler that re-registers cannot
    /// re-enter dispatch. Runs between the scheduler tick and the queue drain,
    /// so a timer becoming due on step N dispatches on step N.
    public func advanceUpdateTimers(gameClock: GameClock?) {
        let firings = world.updateTimers.advanceStep(
            stepSeconds: world.fixedStepSeconds, gameClock: gameClock
        )
        for firing in firings {
            let name = firing.slot.family == .real
                ? PapyrusEngineEvents.onUpdate
                : PapyrusEngineEvents.onUpdateGameTime
            for target in updateTargets(of: firing.key, event: name) {
                world.enqueue(PapyrusScriptEvent(
                    target: target, functionName: name, arguments: [], activationDepth: 0
                ))
            }
        }
    }

    /// The registering script, then every other script on the same form that handles
    /// the event: the game relays an update to all scripts on the object.
    /// Alias and effect scripts are
    /// objects of their own, so they neither relay nor hear another's update.
    private func updateTargets(of key: PapyrusInstanceKey, event: String) -> [PapyrusInstanceKey] {
        [key] + scripts(sharingTimersWith: key).filter { sibling in
            sibling != key && world.scriptEvents.definesFunction(event, key: sibling)
        }
    }

    /// Every script on the object of `key`, itself included.
    private func scripts(sharingTimersWith key: PapyrusInstanceKey) -> [PapyrusInstanceKey] {
        let separate = world.activationRuns.aliasInstanceKeys
            .union(world.effectScripts.instanceKeys)
        guard !separate.contains(key) else { return [key] }
        return world.instanceKeys(on: key.reference).filter { !separate.contains($0) }
    }
}

nonisolated extension PapyrusUpdateTimerRegistry {
    /// The first tick a real slot can be due and the first game-hour deadline. A
    /// replaced slot can leave it early, which costs one extra scan and stays correct.
    fileprivate struct EarliestWake {
        let stepSeconds: Double
        var realTick = Int.max
        var gameDeadline = Double.infinity

        init(stepSeconds: Double) {
            self.stepSeconds = stepSeconds
        }

        func isAfter(tick: Int, gameHours: Double, stepSeconds: Double) -> Bool {
            stepSeconds == self.stepSeconds && tick < realTick && gameHours < gameDeadline
        }

        func including(_ wake: Wake) -> Self {
            var copy = self
            switch wake {
            case let .realSteps(startTick, duration):
                copy.realTick = min(realTick, Self.dueTick(
                    startTick: startTick, duration: duration, stepSeconds: stepSeconds
                ))
            case let .gameHours(deadline):
                copy.gameDeadline = min(gameDeadline, deadline)
            }
            return copy
        }

        /// The first tick where `isDue` holds, found with the same arithmetic it uses.
        private static func dueTick(startTick: Int, duration: Double, stepSeconds: Double) -> Int {
            guard duration > 0 else { return startTick }
            guard stepSeconds > 0 else { return Int.max }
            let estimate = (duration / stepSeconds).rounded(.up)
            guard estimate < Double(Int32.max) else { return Int.max }
            var steps = Int(estimate)
            while steps > 0, Double(steps - 1) * stepSeconds >= duration {
                steps -= 1
            }
            while Double(steps) * stepSeconds < duration {
                steps += 1
            }
            return startTick + steps
        }
    }
}
