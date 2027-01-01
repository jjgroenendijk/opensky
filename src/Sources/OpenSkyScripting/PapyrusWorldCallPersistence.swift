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
    /// Every waiting call, oldest first. A call of a script whose magic effect has ended is
    /// left out, because the save has no effect to name it by.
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
        let savedOwner = owner.flatMap(world.savedKey)
        guard
            (owner == nil) == (savedOwner == nil),
            let pending = interpreter.pendingResume, pending.id == call.id
        else { return nil }
        var frames: [PapyrusFrameState] = []
        for frame in interpreter.frames {
            guard let saved = savedFrame(frame) else { return nil }
            frames.append(saved)
        }
        var state = PapyrusCallState(
            wake: savedWake(wake), resume: savedReturn(pending.target), frames: frames
        )
        state.number = call.id
        state.owner = savedOwner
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
            guard let key = world.keysByHandle[handle].flatMap(world.savedKey) else { return nil }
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
        state.function = PapyrusSavedFunction(place: frame.compiled.place, code: frame.function)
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
            return world.savedKey(key).map { .instance($0) } ?? .none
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
            snapshot.scriptTypes = world.savedScriptTypes()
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
            world.activeEffects.makeHeldInstances(of: snapshot.scripts)
            let arrays = snapshot.arrays.map { array in
                PapyrusArray(
                    elementType: PapyrusType(name: array.elementType),
                    elements: array.elements.map { restoredValue($0, arrays: []) ?? .none }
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
            let interpreter = PapyrusRuntime.Interpreter(runtime: world.runtime)
            for (number, saved) in state.frames.enumerated() {
                let place = PapyrusSavedCallPlace(frame: number, chain: state.number)
                guard let frame = frame(saved, at: place, arrays: arrays) else { return false }
                interpreter.frames.append(frame)
            }
            if let owner = state.owner, world.handle(ofSaved: owner) == nil {
                return false
            }
            if
                case let .realSeconds(_, answer?) = state.wake,
                restoredValue(answer, arrays: arrays) == nil
            {
                return false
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
            if let owner = state.owner.flatMap(world.liveKey) {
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
            let place = root.compiled.place
            let isOnInit = place.kind == .method
                && PapyrusRuntime.matches(place.name, PapyrusEngineEvents.onInit)
            return isOnInit ? root.instanceHandle : nil
        }

        /// The installed function when it is still the saved one, and else the saved copy
        /// (docs/skyrim/scripting/papyrus-log.md#functions-from-a-save).
        private func function(
            of saved: PapyrusFrameState, at place: PapyrusSavedCallPlace,
            in index: PapyrusScriptIndex
        ) -> PapyrusCompiledFunction? {
            guard let copy = saved.function else {
                return index.function(ordinal: saved.functionOrdinal).flatMap {
                    $0.function.instructions.count == saved.instructionCount ? $0 : nil
                }
            }
            let installed = index.function(at: copy.place)
            if let installed, installed.function.runsLike(copy.code) {
                return installed
            }
            owner.world.saveLog.changedFunction(
                copy.place, of: saved.script, at: place, isInstalled: installed != nil
            )
            return PapyrusCompiledFunction(copy.code, place: copy.place, isFromSave: true)
        }

        /// Nil drops the whole chain of calls, as one value that is lost does in the game
        /// (docs/skyrim/scripting/papyrus-log.md#a-chain-that-does-not-come-back).
        private func frame(
            _ saved: PapyrusFrameState, at place: PapyrusSavedCallPlace, arrays: [PapyrusArray]
        ) -> PapyrusFrame? {
            let world = owner.world
            let receiver = saved.instance.map {
                restoredValue(.instance($0), arrays: arrays)
            }
            let slots = saved.slots.map { restoredValue($0, arrays: arrays) }
            if receiver == .some(nil) || slots.contains(nil) {
                world.saveLog.droppedChain(at: place)
                return nil
            }
            guard
                let index = world.runtime.index(named: saved.script),
                let function = function(of: saved, at: place, in: index),
                (0 ... saved.instructionCount).contains(saved.instructionIndex)
            else { return nil }
            let fits = zip(slots, function.slotTypes).map { ($0 ?? .none).fits($1) }
            let misfit = fits.firstIndex(of: false)
            guard slots.count == function.slotTypes.count, misfit == nil else {
                world.saveLog.valuesDoNotFit(
                    function.place, of: saved.script,
                    variable: slots.count == function.slotTypes.count
                        ? misfit.map(function.slotName) : nil,
                    at: place
                )
                return nil
            }
            let completion: PapyrusFrameCompletion = switch saved.completion {
            case .root: .root
            case .discard: .discard
            case .assign: .assign(owner.destination(saved.completion))
            }
            let frame = PapyrusFrame(
                owner: index, compiled: function,
                instanceHandle: saved.instance.flatMap(world.handle(ofSaved:)),
                completion: completion
            )
            frame.instructionIndex = saved.instructionIndex
            for (slot, value) in slots.enumerated() {
                frame.setSlot(slot, to: value ?? .none)
            }
            return frame
        }

        /// Nil when the value names a script or an array that did not come back.
        func restoredValue(
            _ saved: PapyrusSavedValue, arrays: [PapyrusArray]
        ) -> PapyrusValue? {
            let world = owner.world
            switch saved {
            case let .instance(key) where world.handle(ofSaved: key) == nil:
                if world.scriptAvailability(named: key.scriptName) == .missing {
                    world.saveLog.unknownValueType(world.savedTypes.name(of: key.scriptName))
                }
                return nil
            case let .array(index) where !arrays.indices.contains(index):
                world.saveLog.missingArray(number: index + 1)
                return nil
            default:
                return runtimeValue(saved, arrays: arrays)
            }
        }

        func runtimeValue(_ saved: PapyrusSavedValue, arrays: [PapyrusArray]) -> PapyrusValue {
            let world = owner.world
            return switch saved {
            case .none: .none
            case let .boolean(flag): .boolean(flag)
            case let .integer(number): .integer(number)
            case let .float(number): .float(number)
            case let .string(text): .string(text)
            case let .instance(key): world.handle(ofSaved: key).map { .object($0) } ?? .none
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
