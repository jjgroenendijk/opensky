// The calls that wait in the world runtime: whose they are and which locks they keep.

import Foundation
public import OpenSkyScriptingInterface

/// The instances that one waiting call keeps other calls away from.
nonisolated struct PapyrusCallLock {
    let call: ObjectIdentifier
    let instances: [PapyrusObjectHandle]
}

/// Nonisolated bookkeeping shared between `PapyrusScheduler.onResume` (a
/// nonisolated closure) and the main-actor world runtime. Both touch it only
/// from the main actor; the class exists because a main-actor closure cannot
/// be stored on the nonisolated scheduler.
nonisolated public final class PapyrusWorldSuspensionTracker {
    public struct StepSummary: Sendable {
        public let resumed: Int
        public let faulted: Int
    }

    private var instanceByID: [UInt64: PapyrusInstanceKey] = [:]
    /// The locks of each waiting call that keeps one.
    private var locksByID: [UInt64: PapyrusCallLock] = [:]
    private var markByID: [UInt64: PapyrusFragmentMark] = [:]
    private var resumed = 0
    private var faulted = 0

    /// Instances whose lock a waiting call holds, or whose `OnInit` waits.
    var lockedInstances: Set<PapyrusObjectHandle> {
        Set(locksByID.values.flatMap(\.instances))
    }

    /// Whether a waiting call other than `interpreter` keeps `instance` locked.
    func isLocked(
        _ instance: PapyrusObjectHandle, for interpreter: PapyrusRuntime.Interpreter
    ) -> Bool {
        locksByID.values.contains {
            $0.call != ObjectIdentifier(interpreter) && $0.instances.contains(instance)
        }
    }

    /// Instances with any suspended call, such as a `Utility.Wait`.
    var suspendedInstances: Set<PapyrusInstanceKey> {
        Set(instanceByID.values)
    }

    /// The mark and instance of each quest fragment that waits in a latent call.
    var fragments: [(mark: PapyrusFragmentMark, instance: PapyrusInstanceKey)] {
        markByID.compactMap { id, mark in instanceByID[id].map { (mark, $0) } }
    }

    /// The fragment whose call `id` waits.
    func fragment(waiting id: UInt64) -> PapyrusFragmentMark? {
        markByID[id]
    }

    /// The instance whose call `id` waits, or nil for an untracked call.
    public func instance(waiting id: UInt64) -> PapyrusInstanceKey? {
        instanceByID[id]
    }

    /// Tracks the suspension `call` of `instance`.
    public func begin(
        _ call: SuspendedCall, instance: PapyrusInstanceKey, fragment: PapyrusFragmentMark? = nil
    ) {
        instanceByID[call.id] = instance
        markByID[call.id] = fragment
        locksByID[call.id] = call.lock.instances.isEmpty ? nil : call.lock
    }

    /// Drops every suspension owned by a retired instance and returns their ids.
    @discardableResult
    public func forget(instance key: PapyrusInstanceKey) -> Set<UInt64> {
        let ids = Set(instanceByID.filter { $0.value == key }.keys)
        instanceByID = instanceByID.filter { $0.value != key }
        locksByID = locksByID.filter { !ids.contains($0.key) }
        markByID = markByID.filter { !ids.contains($0.key) }
        return ids
    }

    /// The waiting calls of `old` belong to `new` from now on.
    func move(_ old: PapyrusInstanceKey, to new: PapyrusInstanceKey) {
        instanceByID = instanceByID.mapValues { $0 == old ? new : $0 }
    }

    /// Forgets every suspension, as a load does.
    func reset() {
        instanceByID.removeAll()
        locksByID.removeAll()
        markByID.removeAll()
    }

    /// Follows one woken call: a re-suspension is tracked under its new id, a
    /// terminal outcome settles the call.
    public func noteResume(of call: SuspendedCall, outcome: PapyrusRunOutcome) {
        resumed += 1
        let key = instanceByID.removeValue(forKey: call.id)
        locksByID.removeValue(forKey: call.id)
        let mark = markByID.removeValue(forKey: call.id)
        switch outcome {
        case let .suspended(next):
            if let key {
                begin(next, instance: key, fragment: mark)
            }
        case .completed:
            break
        case .faulted:
            faulted += 1
        }
    }

    /// Returns and resets the per-step counters.
    public func drainStep() -> StepSummary {
        defer {
            resumed = 0
            faulted = 0
        }
        return StepSummary(resumed: resumed, faulted: faulted)
    }
}
