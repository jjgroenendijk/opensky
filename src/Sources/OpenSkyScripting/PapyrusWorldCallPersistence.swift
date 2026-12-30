// Snapshot and restore of the script calls that are running or waiting, which the save
// writes as `PCAL`. docs/opensky/scripting/papyrus-world.md#script-state-in-a-save.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsPEX
public import OpenSkyScriptingInterface

/// Saved calls whose scripts still load, with the arrays the whole snapshot shares.
struct PapyrusHeldCallRestores {
    var arrays: [PapyrusArray] = []
    var calls: [PapyrusCallState] = []
}

extension PapyrusWorldRuntime.Lifecycle {
    /// Every waiting call, oldest first. A call of a magic effect's script is left
    /// out, because a load attaches the effect's script again and starts it anew.
    public func callStates() -> PapyrusCallSnapshot {
        CallRestore(owner: self).callStates()
    }

    /// Replaces the waiting calls with the saved ones. Tolerant by design: a call that
    /// names a script, a function, or an instance that is not there is counted
    /// (`unrestorableSaveCall`) and dropped. A call whose script still loads waits.
    public func restore(calls snapshot: PapyrusCallSnapshot) {
        CallRestore(owner: self).restore(calls: snapshot)
    }

    /// Restores each held call whose scripts are loaded now.
    func resumeHeldCallRestores() {
        let storyWaits = world.restoredStoryWaits
        world.restoredStoryWaits = []
        for ask in storyWaits {
            ask()
        }
        guard !world.heldCallRestores.calls.isEmpty else { return }
        let held = world.heldCallRestores
        var waiting: [PapyrusCallState] = []
        for state in held.calls {
            let scripts = Set(state.frames.map(\.script))
            let availability = scripts.map { world.scriptAvailability(named: $0) }
            if availability.contains(.loading) {
                waiting.append(state)
            } else if !restoreCall(state, arrays: held.arrays) {
                world.skips.note(.unrestorableSaveCall)
            }
        }
        world.heldCallRestores.calls = waiting
        if waiting.isEmpty {
            world.heldCallRestores.arrays = []
        }
    }

    private func restoreCall(_ state: PapyrusCallState, arrays: [PapyrusArray]) -> Bool {
        CallRestore(owner: self).restoreCall(state, arrays: arrays)
    }

    private func frame(_ saved: PapyrusFrameState, arrays: [PapyrusArray]) -> PapyrusFrame? {
        CallRestore(owner: self).frame(saved, arrays: arrays)
    }

    private func destination(_ saved: PapyrusSavedReturn) -> PexValue {
        if case let .assign(name?) = saved {
            return .identifier(name)
        }
        return .null
    }

    /// The wait a restored call starts. A quest wait gets a new token, because the
    /// saved one means nothing in this session.
    private func request(
        for call: PapyrusCallState, returnType: PapyrusType, arrays: [PapyrusArray]
    ) -> PapyrusNativeSuspension {
        switch call.wake {
        case let .realSeconds(seconds, answer):
            guard let answer else { return .realSeconds(seconds) }
            return .realSecondsAnswering(seconds, runtimeValue(answer, arrays: arrays))
        case let .menuSeconds(seconds):
            return .realSecondsWithMenus(seconds)
        case let .gameHours(hours):
            return .gameHours(hours)
        case let .questFragments(quest, answer):
            return questWait(
                quest, value: runtimeValue(answer, arrays: arrays), start: nil,
                tickets: call.awaitedTickets
            )
        case let .questStart(quest, thenFragments):
            return questWait(
                quest, value: .boolean(true), start: thenFragments ? .thenFragments : .only
            )
        case let .storyWalk(number):
            return .external(storyWait(number))
        case .lost:
            return .realSecondsAnswering(0, returnType.defaultValue)
        }
    }

    /// The answer can come at once, before the call is in the scheduler, so it waits for the
    /// next step.
    private func storyWait(_ number: UInt64) -> UInt64 {
        world.questRuns.storyWalkToken { [weak world] answer in
            world?.restoredStoryWaits.append { world?.awaitStoryEvent?(number, answer) }
            return number
        }
    }

    private func questWait(
        _ quest: ReferenceKey, value: PapyrusValue, start: PapyrusLatentQuestWait.StartWait?,
        tickets: Range<UInt64>? = nil
    ) -> PapyrusNativeSuspension {
        let token = world.nextLatentQuestToken
        world.nextLatentQuestToken &+= 1
        world.latentQuestWaits.append(PapyrusLatentQuestWait(
            token: token, quest: quest, value: value, start: start, tickets: tickets
        ))
        return .external(token)
    }

    private func runtimeValue(_ saved: PapyrusSavedValue, arrays: [PapyrusArray]) -> PapyrusValue {
        CallRestore(owner: self).runtimeValue(saved, arrays: arrays)
    }
}

/// Turns waiting calls and script variables into their saved form.
struct PapyrusCallSaver {
    let world: PapyrusWorldRuntime
    /// Each array the calls hold, at its index in the snapshot.
    private(set) var arrays: [PapyrusArray] = []
    private var arrayIndices: [ObjectIdentifier: Int] = [:]

    init(world: PapyrusWorldRuntime) {
        self.world = world
    }

    mutating func state(
        of call: SuspendedCall, wake: PapyrusScheduler.PendingWake
    ) -> PapyrusCallState? {
        let owner = world.suspensionTracker.instance(waiting: call.id)
        let interpreter = call.continuation.interpreter
        guard
            owner?.effectRun == nil, let pending = interpreter.pendingResume,
            pending.id == call.id
        else { return nil }
        var frames: [PapyrusFrameState] = []
        for frame in interpreter.frames {
            guard let saved = savedFrame(frame) else { return nil }
            frames.append(saved)
        }
        var state = PapyrusCallState(
            wake: savedWake(wake), resume: savedReturn(pending.target), frames: frames
        )
        state.owner = owner
        state.holdsInstance = call.holdsInstance
        state.nativeScript = call.nativeCall.scriptName
        state.nativeFunction = call.nativeCall.functionName
        state.returnType = call.nativeCall.returnType.name
        state.fragment = world.suspensionTracker.fragment(waiting: call.id)
        if case let .external(token, nil) = wake {
            state.awaitedTickets = world.latentQuestWaits.first { $0.token == token }?.tickets
        }
        return state
    }

    private mutating func savedFrame(_ frame: PapyrusFrame) -> PapyrusFrameState? {
        var instance: PapyrusInstanceKey?
        if let handle = frame.instanceHandle {
            guard let key = world.keysByHandle[handle], key.effectRun == nil else { return nil }
            instance = key
        }
        let completion: PapyrusSavedReturn = switch frame.completion {
        case .root: .root
        case .discard: .discard
        case let .assign(destination): .assign(destination.stringValue)
        }
        var state = PapyrusFrameState(
            script: frame.ownerScript.name, functionOrdinal: frame.compiled.ordinal,
            instructionCount: frame.function.instructions.count,
            instance: instance, completion: completion
        )
        state.instructionIndex = frame.instructionIndex
        state.slots = frame.slots.map { saved($0) }
        return state
    }

    private func savedReturn(_ target: PapyrusResumeTarget) -> PapyrusSavedReturn {
        switch target {
        case .root: .root
        case let .assign(destination): .assign(destination.stringValue)
        }
    }

    private mutating func savedWake(_ wake: PapyrusScheduler.PendingWake) -> PapyrusSavedWake {
        switch wake {
        case let .realSeconds(seconds, answer):
            return .realSeconds(seconds, answer: answer.map { saved($0) })
        case let .menuSeconds(seconds):
            return .menuSeconds(seconds)
        case let .gameHours(hours):
            return .gameHours(hours)
        case let .external(_, answer?):
            return .realSeconds(0, answer: saved(answer))
        case let .external(token, nil):
            if let number = world.storyWalkWaits[token] {
                return .storyWalk(number)
            }
            if world.fadeWaits.contains(token) {
                return .realSeconds(Double(ObjectFades.timeLimit), answer: nil)
            }
            guard let wait = world.latentQuestWaits.first(where: { $0.token == token }) else {
                return .lost
            }
            if let start = wait.start {
                return .questStart(quest: wait.quest, thenFragments: start == .thenFragments)
            }
            return .questFragments(quest: wait.quest, answer: saved(wait.value))
        }
    }

    mutating func saved(_ value: PapyrusValue) -> PapyrusSavedValue {
        switch value {
        case .none: return .none
        case let .boolean(flag): return .boolean(flag)
        case let .integer(number): return .integer(number)
        case let .float(number): return .float(number)
        case let .string(text): return .string(text)
        case let .object(handle): return savedObject(handle)
        case let .array(array):
            if let known = arrayIndices[ObjectIdentifier(array)] {
                return .array(known)
            }
            arrayIndices[ObjectIdentifier(array)] = arrays.count
            arrays.append(array)
            return .array(arrays.count - 1)
        }
    }

    private func savedObject(_ handle: PapyrusObjectHandle) -> PapyrusSavedValue {
        if let key = world.keysByHandle[handle] {
            return key.effectRun == nil ? .instance(key) : .none
        }
        if let key = world.opaqueKeysByHandle[handle] {
            return .reference(key)
        }
        if let slot = world.aliasSlotsByHandle[handle] {
            return .alias(quest: slot.quest, id: slot.aliasID)
        }
        return .none
    }
}

extension PapyrusWorldRuntime.Lifecycle {
    /// Saves the running script calls and restores them from a save.
    struct CallRestore {
        let owner: PapyrusWorldRuntime.Lifecycle

        func callStates() -> PapyrusCallSnapshot {
            let world = owner.world
            var saver = PapyrusCallSaver(world: world)
            var snapshot = PapyrusCallSnapshot()
            for (call, wake) in world.scheduler.pendingWaits {
                if let state = saver.state(of: call, wake: wake) {
                    snapshot.calls.append(state)
                }
            }
            snapshot.scripts = saver.savedScripts()
            snapshot.fragmentEvents = world.eventQueue.compactMap { event in
                event.fragment.map { mark in
                    PapyrusSavedFragmentEvent(
                        target: event.target, function: event.functionName, mark: mark
                    )
                }
            }
            snapshot.questScripts = world.questRuns.savedQuestScripts()
            snapshot.registrations = world.savedRegistrations()
            snapshot.openUserLogs = world.runtime.scriptLog.book?.openUserLogs ?? []
            // An element is never an array, so the list does not grow in this loop.
            for array in saver.arrays {
                snapshot.arrays.append(PapyrusSavedArray(
                    elementType: array.elementType.name,
                    elements: array.elements.map { saver.saved($0) }
                ))
            }
            return snapshot
        }

        func restore(calls snapshot: PapyrusCallSnapshot) {
            let world = owner.world
            world.scheduler.cancelAll()
            world.suspensionTracker.reset()
            world.latentQuestWaits.removeAll()
            world.runtime.scriptLog.book?.restoreUserLogs(snapshot.openUserLogs)
            let arrays = snapshot.arrays.map { array in
                PapyrusArray(
                    elementType: PapyrusType(name: array.elementType),
                    elements: array.elements.map { owner.runtimeValue($0, arrays: []) }
                )
            }
            world.questRuns.restore(questScripts: snapshot.questScripts)
            restore(scripts: snapshot.scripts, arrays: arrays)
            restore(fragments: snapshot)
            world.restore(registrations: snapshot.registrations)
            world.heldCallRestores = PapyrusHeldCallRestores(arrays: arrays, calls: snapshot.calls)
            owner.resumeHeldCallRestores()
        }

        /// The queued fragments wait again under their saved tickets, so the calls that wait
        /// for them still do.
        private func restore(fragments snapshot: PapyrusCallSnapshot) {
            let world = owner.world
            for saved in snapshot.fragmentEvents where world.instancesByKey[saved.target] != nil {
                var event = PapyrusScriptEvent(
                    target: saved.target, functionName: saved.function, arguments: []
                )
                event.fragment = saved.mark
                world.eventQueue.append(event)
            }
            let tickets = snapshot.fragmentEvents.map(\.mark.ticket)
                + snapshot.calls.compactMap(\.fragment?.ticket)
                + snapshot.calls.compactMap(\.awaitedTickets?.upperBound)
            world.nextFragmentTicket = max(
                world.nextFragmentTicket, tickets.max().map { $0 &+ 1 } ?? 0
            )
        }

        func restoreCall(_ state: PapyrusCallState, arrays: [PapyrusArray]) -> Bool {
            let world = owner.world
            if let owner = state.owner, world.instancesByKey[owner] == nil {
                return false
            }
            let interpreter = PapyrusRuntime.Interpreter(runtime: world.runtime)
            for saved in state.frames {
                guard let frame = owner.frame(saved, arrays: arrays) else { return false }
                interpreter.frames.append(frame)
            }
            guard !interpreter.frames.isEmpty || state.resume == .root else { return false }
            let returnType = PapyrusType(name: state.returnType)
            let call = PapyrusNativeCall(
                kind: .staticFunction,
                scriptName: state.nativeScript,
                functionName: state.nativeFunction,
                receiver: nil,
                arguments: [],
                returnType: returnType
            )
            interpreter.lockedInstance = state.holdsInstance
                ? interpreter.frames.last?.instanceHandle : nil
            interpreter.initializingInstance = initializingInstance(of: interpreter)
            let suspended = interpreter.natives.suspend(
                call: call,
                request: owner.request(for: state, returnType: returnType, arrays: arrays),
                target: state.resume == .root ? .root : .assign(owner.destination(state.resume)),
                holdsInstance: state.holdsInstance
            )
            if let owner = state.owner {
                world.suspensionTracker.begin(
                    suspended, instance: owner, fragment: state.fragment
                )
            }
            world.scheduler.schedule(.suspended(suspended))
            return true
        }

        /// The instance whose `OnInit` the call runs, or nil for another call.
        private func initializingInstance(
            of interpreter: PapyrusRuntime.Interpreter
        ) -> PapyrusObjectHandle? {
            guard let root = interpreter.frames.first else { return nil }
            let isOnInit = root.ownerScript.states.contains { state in
                root.owner.function(
                    named: PapyrusEngineEvents.onInit, state: state.name
                ) === root.compiled
            }
            return isOnInit ? root.instanceHandle : nil
        }

        func frame(_ saved: PapyrusFrameState, arrays: [PapyrusArray]) -> PapyrusFrame? {
            let world = owner.world
            guard
                let index = world.runtime.index(named: saved.script),
                let function = index.function(ordinal: saved.functionOrdinal),
                function.function.instructions.count == saved.instructionCount,
                function.slotDefaults.count == saved.slots.count,
                (0 ... saved.instructionCount).contains(saved.instructionIndex)
            else { return nil }
            var handle: PapyrusObjectHandle?
            if let instance = saved.instance {
                guard let live = world.instancesByKey[instance] else { return nil }
                handle = live
            }
            let completion: PapyrusFrameCompletion = switch saved.completion {
            case .root: .root
            case .discard: .discard
            case .assign: .assign(owner.destination(saved.completion))
            }
            let frame = PapyrusFrame(
                owner: index, compiled: function, instanceHandle: handle, completion: completion
            )
            frame.instructionIndex = saved.instructionIndex
            for (slot, value) in saved.slots.enumerated() {
                frame.setSlot(slot, to: owner.runtimeValue(value, arrays: arrays))
            }
            return frame
        }

        func runtimeValue(_ saved: PapyrusSavedValue, arrays: [PapyrusArray]) -> PapyrusValue {
            let world = owner.world
            return switch saved {
            case .none: .none
            case let .boolean(flag): .boolean(flag)
            case let .integer(number): .integer(number)
            case let .float(number): .float(number)
            case let .string(text): .string(text)
            case let .instance(key): world.instancesByKey[key].map { .object($0) } ?? .none
            case let .reference(key): .object(world.activationRuns.objectHandle(for: key))
            case let .alias(quest, id):
                .object(world.questRuns.aliasSlotHandle(PapyrusAliasSlot(
                    quest: quest,
                    aliasID: id
                )))
            case let .array(index): arrays.indices.contains(index) ? .array(arrays[index]) : .none
            }
        }
    }
}
