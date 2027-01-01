// A script call that waits at a save goes on after the load: a timer wait keeps its
// remaining time, and a wait on a queued quest start gets the start's answer.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyFormatsPEX
@testable import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusWorldCallPersistenceTests {
    private static let scriptName = "WaiterScript"
    private static let key = PapyrusWorldFixture.key(objectID: 1, script: scriptName)
    private static let quest = ReferenceKey.plugin(
        name: PapyrusWorldFixture.pluginName, objectID: 0x900
    )

    @Test("a call that waits on a timer goes on after the load with the time it had left")
    func timerWaitContinuesAfterALoad() throws {
        let body = PapyrusWorldFixture.probeBody(note: "woke", waitSeconds: 3)
        let saved = try Self.world(onLoad: body)
        saved.world.scriptEvents.stepFixed()
        saved.world.scriptEvents.stepFixed()
        let snapshot = saved.world.callStates()

        let call = try #require(snapshot.calls.first)
        #expect(snapshot.calls.count == 1)
        #expect(call.owner == Self.key)
        #expect(call.frames.map(\.script.localizedLowercase) == [Self.scriptName.lowercased()])
        guard case let .realSeconds(remaining, answer) = call.wake else {
            Issue.record("the wake is \(call.wake)")
            return
        }
        #expect(remaining > 0 && remaining < 3)
        #expect(answer == nil)

        let loaded = try Self.world(onLoad: body, queued: false)
        loaded.world.lifecycle.restore(calls: snapshot)
        #expect(loaded.world.callStates() == snapshot, "a restored call saves the same again")

        let stepsWithoutLoad = Self.stepsUntilNote(saved)
        let stepsAfterLoad = Self.stepsUntilNote(loaded)
        #expect(stepsWithoutLoad > 0)
        #expect(stepsAfterLoad == stepsWithoutLoad)
        #expect(loaded.probe.notes == ["woke"])
        #expect(loaded.world.callStates().isEmpty)
    }

    @Test("a call that waits on a queued quest start gets the start's answer after the load")
    func questStartWaitIsAnsweredAfterALoad() throws {
        let saved = try Self.world(onLoad: Self.askerBody)
        var reports: [PapyrusValue] = []
        Self.answerStarts(of: saved) { reports.append($0) }
        saved.world.scriptEvents.stepFixed()
        let snapshot = saved.world.callStates()

        let call = try #require(snapshot.calls.first)
        #expect(call.wake == .questStart(quest: Self.quest, thenFragments: false))
        #expect(call.resume == .assign("started"))
        #expect(reports.isEmpty)

        let loaded = try Self.world(onLoad: Self.askerBody, queued: false)
        var loadedReports: [PapyrusValue] = []
        Self.answerStarts(of: loaded) { loadedReports.append($0) }
        loaded.world.lifecycle.restore(calls: snapshot)
        loaded.world.scriptEvents.stepFixed()
        #expect(loadedReports.isEmpty, "the start has not ended yet")

        loaded.world.questRuns.answerStartWaits(of: Self.quest, started: true)
        PapyrusWorldFixture.drain(loaded.world)
        #expect(loadedReports == [.boolean(true)])
        #expect(loaded.world.skips.counts[.unrestorableSaveCall] == nil)
    }

    @Test("registrations come back in their order, with the last state of a line of sight")
    func registrationsRoundTrip() throws {
        let body = PapyrusWorldFixture.probeBody(note: "loaded")
        let saved = try Self.world(onLoad: body)
        let kinds: [PapyrusSavedRegistration.Kind] = [
            .sleep, .trackedStats,
            .lineOfSight(viewer: .player, target: .generated(2), mode: .both, sees: true),
            .lineOfSight(viewer: .player, target: .generated(1), mode: .singleGain, sees: nil),
            .animationEvent(sender: .player, name: "FootLeft")
        ]
        for kind in kinds {
            saved.world.register(Self.key, for: kind)
        }
        var snapshot = saved.world.callStates()
        #expect(snapshot.registrations.map(\.kind) == kinds)

        let loaded = try Self.world(onLoad: body, queued: false)
        snapshot.registrations.append(PapyrusSavedRegistration(
            target: .generated(77), script: Self.scriptName, kind: .sleep
        ))
        loaded.world.lifecycle.restore(calls: snapshot)
        #expect(loaded.world.savedRegistrations().map(\.kind) == kinds)
        #expect(loaded.world.skips.counts[.unknownSaveRegistration] == 1)
        let events = loaded.world.scriptEvents.queueLineOfSightEvents { _ in .checked(true) }
        #expect(events == 0, "the state did not change, so the load repeats no event")
    }

    @Test("a load drops the calls of the session it replaces")
    func aLoadCancelsTheOldCalls() throws {
        let body = PapyrusWorldFixture.probeBody(note: "woke", waitSeconds: 3)
        let world = try Self.world(onLoad: body)
        world.world.scriptEvents.stepFixed()
        #expect(world.world.callStates().calls.count == 1)

        world.world.lifecycle.restore(calls: .empty)
        PapyrusWorldFixture.drain(world.world)
        #expect(world.probe.notes.isEmpty)
        #expect(world.world.callStates().isEmpty)
    }

    @Test("a saved call that cannot continue is counted and dropped")
    func unknownScriptOrChangedFunctionIsCounted() throws {
        let body = PapyrusWorldFixture.probeBody(note: "woke", waitSeconds: 3)
        let saved = try Self.world(onLoad: body)
        saved.world.scriptEvents.stepFixed()
        let good = try #require(saved.world.callStates().calls.first)

        var unknownScript = good
        unknownScript.frames[0].script = "NoSuchScript"
        var changedFunction = good
        changedFunction.frames[0].function = nil
        changedFunction.frames[0].instructionCount += 1
        var unknownOwner = good
        unknownOwner.owner = PapyrusWorldFixture.key(objectID: 77, script: Self.scriptName)
        var snapshot = PapyrusCallSnapshot()
        snapshot.calls = [unknownScript, changedFunction, unknownOwner]

        let loaded = try Self.world(onLoad: body, queued: false)
        loaded.world.lifecycle.restore(calls: snapshot)
        #expect(loaded.world.skips.counts[.unrestorableSaveCall] == 3)
        #expect(loaded.world.callStates().isEmpty)
    }

    @Test("a wait the save does not keep goes on at the next step with the default answer")
    func aLostWaitResumesWithTheDefault() throws {
        let saved = try Self.world(onLoad: Self.askerBody)
        Self.answerStarts(of: saved) { _ in }
        saved.world.scriptEvents.stepFixed()
        var snapshot = saved.world.callStates()
        snapshot.calls[0].wake = .lost
        snapshot.calls[0].returnType = "Bool"

        let loaded = try Self.world(onLoad: Self.askerBody, queued: false)
        var reports: [PapyrusValue] = []
        Self.answerStarts(of: loaded) { reports.append($0) }
        loaded.world.lifecycle.restore(calls: snapshot)
        PapyrusWorldFixture.drain(loaded.world)
        #expect(reports == [.boolean(false)])
    }

    @Test("objects and a shared array in a waiting call come back after the load")
    func objectsAndSharedArraysRoundTrip() throws {
        let saved = try Self.world(onLoad: Self.holderBody)
        saved.world.scriptEvents.stepFixed()
        let snapshot = saved.world.callStates()

        let call = try #require(snapshot.calls.first)
        #expect(snapshot.arrays.count == 1, "two variables share one array")
        #expect(snapshot.arrays.first?.elements == [.integer(4), .integer(0)])
        #expect(call.frames.first?.slots.contains(.instance(Self.key)) == true)
        #expect(call.frames.first?.slots.filter { $0 == .array(0) }.count == 2)

        let loaded = try Self.world(onLoad: Self.holderBody, queued: false)
        loaded.world.lifecycle.restore(calls: snapshot)
        #expect(loaded.world.callStates() == snapshot)
    }

    @Test("objects and arrays in script variables come back, and share the calls' arrays")
    func scriptVariablesRoundTrip() throws {
        let saved = try Self.world(onLoad: Self.holderBody)
        saved.world.scriptEvents.stepFixed()
        let array = PapyrusArray(elementType: PapyrusType(name: "Int"), elements: [.integer(7)])
        let ghost = ReferenceKey.plugin(name: "gone.esp", objectID: 5)
        try Self.set("friend", to: .object(saved.world.objectHandle(for: ghost)), in: saved.world)
        try Self.set("list", to: .array(array), in: saved.world)
        try Self.set("same", to: .array(array), in: saved.world)
        let snapshot = saved.world.callStates()
        #expect(snapshot.arrays.count == 2)
        #expect(snapshot.scripts.map(\.script) == [Self.key.scriptName])

        let loaded = try Self.world(onLoad: Self.holderBody, queued: false)
        loaded.world.lifecycle.restore(instanceStates: saved.world.lifecycle.instanceStates())
        loaded.world.lifecycle.restore(calls: snapshot)
        #expect(loaded.world.callStates() == snapshot)
        guard
            case let .array(first)? = try Self.value("list", in: loaded.world),
            case let .array(second)? = try Self.value("same", in: loaded.world)
        else {
            Issue.record("the arrays did not come back")
            return
        }
        #expect(first === second)
        #expect(first.elements == [.integer(7)])
    }

    @Test("a saved variable of a script that is gone is counted")
    func aMissingScriptIsCounted() throws {
        let loaded = try Self.world(onLoad: Self.holderBody, queued: false)
        var snapshot = PapyrusCallSnapshot()
        snapshot.scripts = [PapyrusSavedScript(
            target: .generated(3), script: "ghost",
            variables: [.init(declaringScript: "ghost", name: "x", value: .integer(1))]
        )]
        loaded.world.lifecycle.restore(calls: snapshot)
        #expect(loaded.world.skips.counts[.unknownSaveScript] == 1)
    }
}

// MARK: Fixtures

extension PapyrusWorldCallPersistenceTests {
    private static func set(
        _ name: String, to value: PapyrusValue, in world: PapyrusWorldRuntime
    ) throws {
        let handle = try #require(world.instancesByKey[key])
        let instance = try #require(world.runtime.instance(for: handle))
        #expect(instance.setValue(value, named: name, declaredBy: scriptName))
    }

    private static func value(
        _ name: String, in world: PapyrusWorldRuntime
    ) throws -> PapyrusValue? {
        let handle = try #require(world.instancesByKey[key])
        return try #require(world.runtime.instance(for: handle))
            .value(named: name, declaredBy: scriptName)
    }

    private struct World {
        let world: PapyrusWorldRuntime
        let probe: PapyrusWorldProbeDispatch
    }

    /// `started = Probe.Start()`, then `Probe.Report(started)`.
    private static var askerBody: PexFunction {
        PexFixture.runtimeFunction(
            locals: [PexTypedName(name: "started", typeName: "Bool")],
            instructions: [
                PapyrusTestSupport.instruction(
                    .callStatic, .identifier("Probe"), .identifier("Start"),
                    .identifier("started"), .integer(0)
                ),
                PapyrusTestSupport.instruction(
                    .callStatic, .identifier("Probe"), .identifier("Report"),
                    .identifier("::nonevar"), .integer(1), .identifier("started")
                )
            ]
        )
    }

    /// `me = self`, `first = new Int[2]`, `first[0] = 4`, `second = first`, then
    /// `Utility.Wait(3)`.
    private static var holderBody: PexFunction {
        PexFixture.runtimeFunction(
            locals: [
                PexTypedName(name: "me", typeName: scriptName),
                PexTypedName(name: "first", typeName: "Int[]"),
                PexTypedName(name: "second", typeName: "Int[]")
            ],
            instructions: [
                PapyrusTestSupport.instruction(.assign, .identifier("me"), .identifier("self")),
                PapyrusTestSupport.instruction(.arrayCreate, .identifier("first"), .integer(2)),
                PapyrusTestSupport.instruction(
                    .arraySetElement, .identifier("first"), .integer(0), .integer(4)
                ),
                PapyrusTestSupport.instruction(
                    .assign, .identifier("second"), .identifier("first")
                ),
                PapyrusTestSupport.instruction(
                    .callStatic, .identifier("Utility"), .identifier("Wait"),
                    .identifier("::nonevar"), .integer(1), .float(3)
                )
            ]
        )
    }

    /// `Probe.Start` waits for the queued start of the quest; `Probe.Report` hands its
    /// argument to `report`.
    private static func answerStarts(
        of fixture: World, report: @escaping (PapyrusValue) -> Void
    ) {
        let world = fixture.world
        fixture.probe.probeHandler = { [weak world] call, _ in
            if PapyrusRuntime.matches(call.functionName, "Start") {
                return world?.questRuns.awaitQuestStart(of: quest, thenFragments: false)
            }
            if PapyrusRuntime.matches(call.functionName, "Report") {
                report(call.arguments.first ?? .none)
                return .returned(.none)
            }
            return nil
        }
    }

    private static func stepsUntilNote(_ fixture: World) -> Int {
        for step in 1 ... 16 {
            fixture.world.scriptEvents.stepFixed()
            if !fixture.probe.notes.isEmpty {
                return step
            }
        }
        return 0
    }

    /// A world with the waiter attached, whose `OnLoad` is `body`. The event is queued
    /// unless `queued` is false: the world a save loads into has the same script and no event.
    private static func world(onLoad body: PexFunction, queued: Bool = true) throws -> World {
        let probe = PapyrusWorldProbeDispatch()
        let script = PapyrusWorldFixture.eventScript(
            scriptName, events: [("OnLoad", body)],
            variables: [("friend", "ObjectReference"), ("list", "Int[]"), ("same", "Int[]")].map {
                PexVariable(name: $0.0, typeName: $0.1, userFlags: 0, initialValue: .null)
            }
        )
        let world = PapyrusWorldFixture.worldRuntime(
            objects: [script], nativeDispatch: probe, fixedStepSeconds: 1
        )
        world.runtime.nativeTiming = .runToEnd
        try world.attach(
            cell: PapyrusWorldFixture.cell,
            references: PapyrusWorldFixture.index([PapyrusWorldFixture.referenceEntry(
                objectID: 1, scripts: [.init(scriptName, properties: [])]
            )]),
            formIDResolver: PapyrusWorldFixture.resolver,
            firstIntegration: true
        )
        world.eventQueue = queued
            ? [PapyrusScriptEvent(target: key, functionName: "OnLoad", arguments: [])]
            : []
        return World(world: world, probe: probe)
    }
}
