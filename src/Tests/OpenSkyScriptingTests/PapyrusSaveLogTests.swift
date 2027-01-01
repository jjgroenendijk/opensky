// The script log lines of a load, and the calls a load drops or runs from the saved copy.
// See docs/skyrim/scripting/papyrus-log.md#functions-from-a-save.

import OpenSkyFormatsCore
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusSaveLogTests {
    private static let script = "WaiterScript"
    private static let key = PapyrusWorldFixture.key(objectID: 1, script: script)

    private let probe = PapyrusWorldProbeDispatch()

    private func world(
        onLoad body: PexFunction? = nil, variables: [(String, String)] = [], name: String = script
    ) throws -> PapyrusWorldRuntime {
        let world = PapyrusWorldFixture.worldRuntime(
            objects: [PapyrusWorldFixture.eventScript(
                name, events: body.map { [("OnLoad", $0)] } ?? [],
                variables: variables.map {
                    PexVariable(
                        name: $0.0, typeName: $0.1, userFlags: 0, initialValue: .null
                    )
                }
            )],
            nativeDispatch: probe, fixedStepSeconds: 1
        )
        try world.attach(
            cell: PapyrusWorldFixture.cell,
            references: PapyrusWorldFixture.index([PapyrusWorldFixture.referenceEntry(
                objectID: 1, scripts: [.init(name, properties: [])]
            )]),
            formIDResolver: PapyrusWorldFixture.resolver,
            firstIntegration: true
        )
        world.eventQueue = []
        return world
    }

    /// The save of a world whose `OnLoad` waits.
    private func savedWait(_ body: PexFunction) throws -> PapyrusCallSnapshot {
        let saved = try world(onLoad: body)
        saved.eventQueue = [PapyrusScriptEvent(
            target: Self.key, functionName: "OnLoad", arguments: []
        )]
        saved.scriptEvents.stepFixed()
        var snapshot = saved.callStates()
        #expect(snapshot.calls.count == 1)
        snapshot.calls[0].number = 31
        return snapshot
    }

    private func lines(_ world: PapyrusWorldRuntime) -> [String] {
        world.runtime.scriptLog.lines.messages
    }

    @Test func changedVariablesAreNamedOnceAndKeepTheirFreshValue() throws {
        let saved = try world(variables: [("gone", "Int"), ("count", "Int"), ("friend", "OldType")])
        let types = saved.savedScriptTypes()
        let instance = try #require(saved.lifecycle.instanceStates().first)
        let state = PapyrusInstanceState(
            key: instance.key, activeState: instance.activeState,
            variables: ["gone", "count"].map {
                .init(declaringScript: Self.script, name: $0, value: .integer(5))
            },
            hasFiredOnInit: instance.hasFiredOnInit
        )

        let loaded = try world(variables: [("count", "Float"), ("friend", "ObjectReference")])
        loaded.compareTypes(with: types)
        loaded.lifecycle.restore(instanceStates: [state])
        #expect(lines(loaded) == [
            "warning: Variable gone on script WaiterScript loaded from save not found within the "
                + "actual object. This variable will be skipped.",
            "warning: Type of variable count on script WaiterScript, which is Int, doesn't match "
                + "the type loaded in the actual object. This variable will be skipped.",
            "warning: Variable friend on script WaiterScript has an invalid type OldType loaded "
                + "from save. This variable will be skipped."
        ])
        #expect(loaded.skips.counts[.unknownSaveVariable] == 2)
    }

    @Test func aScriptThatIsGoneIsNamedForItsTypeAndEachInstance() throws {
        let saved = try world()
        let loaded = try world(name: "OtherScript")
        loaded.compareTypes(with: saved.savedScriptTypes())
        loaded.lifecycle.restore(instanceStates: saved.lifecycle.instanceStates())
        #expect(lines(loaded) == [
            "warning: Unable to get type WaiterScript referenced by the save game. "
                + "Objects of this type will not be loaded.",
            "error: Unable to re-create a WaiterScript object attached to",
            "error: Object 0x1 not found on load"
        ])
    }

    @Test func oneLostValueDropsTheWholeChain() throws {
        var snapshot = try savedWait(PapyrusWorldFixture.probeBody(note: "woke", waitSeconds: 3))
        snapshot.calls[0].frames.append(snapshot.calls[0].frames[0])
        snapshot.calls[0].frames[1].instance = PapyrusWorldFixture.key(
            objectID: 2, script: "GoneScript"
        )
        let loaded = try world(onLoad: PapyrusWorldFixture.probeBody(note: "woke", waitSeconds: 3))
        loaded.lifecycle.restore(calls: snapshot)
        #expect(loaded.callStates().calls.isEmpty)
        #expect(lines(loaded) == [
            "error: Variable object type gonescript is unknown - data will be ignored",
            "error: Failed to read stack frame 1 in stack 31 from save",
            "error: Failed to load frame 1 data for stack 31 from save game",
            "error: Unable to load stack 31 from save game"
        ])
    }

    @Test func valuesThatDoNotFitDropTheChain() throws {
        let body = PapyrusWorldFixture.probeBody(note: "woke", waitSeconds: 3)
        let tail = [
            "warning: Function WaiterScript.OnLoad in the empty state differs since this save "
                + "game was made - function will not be resumed",
            "error: Failed to load frame 0 data for stack 31 from save game",
            "error: Unable to load stack 31 from save game"
        ]
        var snapshot = try savedWait(body)
        snapshot.calls[0].frames[0].slots.append(.integer(1))
        let longer = try world(onLoad: body)
        longer.lifecycle.restore(calls: snapshot)
        #expect(lines(longer) == tail)
        #expect(longer.callStates().calls.isEmpty)
    }

    @Test(arguments: [
        (PapyrusValue.integer(1), PapyrusType.integer, true), (.integer(1), .float, false),
        (.none, .object("Form"), true), (.none, .boolean, false)
    ])
    func aValueFitsItsOwnKindOfVariable(value: PapyrusValue, type: PapyrusType, fits: Bool) {
        #expect(value.fits(type) == fits)
    }

    @Test func oneScriptOfTheCreationClubIsSilent() throws {
        let world = try world()
        world.saveLog.missingType("ccQDRSSE002_ShelterScript")
        world.saveLog.instancesNotMade([(1, "ccqdrsse002_shelterscript")])
        #expect(lines(world).isEmpty)
    }

    @Test func aMissingArrayIsNamedByItsNumber() throws {
        var snapshot = PapyrusCallSnapshot()
        snapshot.scripts = [PapyrusSavedScript(
            target: Self.key.reference, script: Self.script,
            variables: [.init(declaringScript: Self.script, name: "list", value: .array(25))]
        )]
        let loaded = try world(variables: [("list", "Int[]")])
        loaded.lifecycle.restore(calls: snapshot)
        #expect(lines(loaded) == [
            "error: Array handle 0x1A is missing from the array table - variable value will be "
                + "cleared"
        ])
    }

    @Test func aChangedFunctionGoesOnFromTheSavedCopy() throws {
        let snapshot = try savedWait(PapyrusWorldFixture.probeBody(note: "old", waitSeconds: 3))
        let loaded = try world(
            onLoad: PapyrusWorldFixture.probeBody(note: "new", waitSeconds: 2)
        )
        loaded.lifecycle.restore(calls: snapshot)
        #expect(lines(loaded) == [
            "warning: Function WaiterScript..OnLoad in stack frame 0 in stack 31 differs from the "
                + "in-game resource files - using version from save"
        ])
        for _ in 0 ..< 5 {
            loaded.scriptEvents.stepFixed()
        }
        #expect(probe.notes == ["old"])
    }

    @Test func aFunctionThatIsGoneGoesOnFromTheSavedCopy() throws {
        let snapshot = try savedWait(PapyrusWorldFixture.probeBody(note: "old", waitSeconds: 3))
        let loaded = try world()
        loaded.lifecycle.restore(calls: snapshot)
        #expect(lines(loaded) == [
            "warning: Function WaiterScript..OnLoad in stack frame 0 in stack 31 doesn't exist in "
                + "the in-game resource files - using version from save"
        ])
        for _ in 0 ..< 5 {
            loaded.scriptEvents.stepFixed()
        }
        #expect(probe.notes == ["old"])
    }
}
