// Magic effect scripts: an MGEF's VMAD script runs while its effect runs on an actor,
// driven by active-effect writes in the world-state journal.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyMagicInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusMagicEffectScriptTests {
    private static let pluginName = "Base.esm"
    private static let effectID: UInt32 = 0x800
    static let effectKey = ReferenceKey.plugin(name: "base.esm", objectID: effectID)
    private static let casterKey = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0xCCC)
    static let effectScript = "FireEffectScript"
    /// The instance of the first run in a session.
    static let instanceKey = PapyrusInstanceKey(
        reference: .player, scriptName: effectScript, effectRun: 1
    )

    let session: PapyrusWorldFixture.Session
    private let registry: PapyrusNativeRegistry

    init() throws {
        try self.init(startBody: PapyrusWorldFixture.probeBody(note: "oneffectstart"))
    }

    /// `startBody` is the `OnEffectStart` of the effect's script.
    init(startBody: PexFunction) throws {
        let lever = try PapyrusWorldFixture.referenceEntry(
            objectID: PapyrusNativeReferenceFixture.leverID,
            scripts: [VMADFixture.Script("Lever", properties: [])]
        )
        session = PapyrusWorldFixture.session(
            objects: [
                PapyrusWorldFixture.eventScript(Self.effectScript, events: [
                    ("OnInit", PapyrusWorldFixture.probeBody(note: "oninit")),
                    ("OnEffectStart", startBody),
                    ("OnEffectFinish", PapyrusWorldFixture.probeBody(note: "oneffectfinish"))
                ], variables: [PexVariable(
                    name: "me", typeName: "ActiveMagicEffect", userFlags: 0, initialValue: .null
                )]),
                PapyrusWorldFixture.eventScript("Lever", events: [
                    ("OnMagicEffectApply", PapyrusWorldFixture.probeBody(note: "lever.apply"))
                ])
            ],
            entries: [lever]
        )
        PapyrusWorldFixture.drain(session.world)
        session.bridge.stores.magicEffectStore = try Self.store()
        session.bridge.effectEvents.queueMagicEffectEvents()
        registry = PapyrusWorldFixture.registry(for: session)
    }

    static func store() throws -> MagicEffectStore {
        let vmad = VMADFixture.payload(scripts: [VMADFixture.Script(effectScript, properties: [])])
        let record = ESMFixture.record(
            "MGEF",
            formID: effectID,
            data: ESMFixture.field("EDID", ESMFixture.zstring("FireEffect"))
                + ESMFixture.field("VMAD", vmad)
                + ESMFixture.field("DATA", MagicEffectFixture.data())
        )
        let file = try ESMFixture.plugin(records: [record])
        return MagicEffectStore(plugins: [(pluginName, file)])
    }

    static func effect(
        sequence: UInt64,
        caster: ReferenceKey? = casterKey
    ) -> ActiveEffect {
        ActiveEffect(
            sequence: sequence,
            source: ActiveEffectSource(kind: .spell, record: effectKey),
            effect: effectKey,
            caster: caster,
            mode: .modifier,
            isDetrimental: true,
            duration: 5,
            values: [ActiveEffectValue(index: -1, magnitude: 10)]
        )
    }

    func write(_ effects: [ActiveEffect], on key: ReferenceKey = .player) {
        if effects.isEmpty {
            session.worldState.reset(.activeEffects, for: key)
        } else {
            session.worldState.set(ActiveEffectState(effects: effects), for: key)
        }
        session.bridge.effectEvents.queueMagicEffectEvents()
        PapyrusWorldFixture.drain(session.world)
    }

    private func call(_ name: String, script: String = "ActiveMagicEffect") -> PapyrusNativeResult {
        registry.invoke(PapyrusWorldFixture.methodCall(
            script, name, receiver: session.world.instancesByKey[Self.instanceKey]
        ))
    }

    @Test func startingEffectRunsInitThenStartAndEndingItRunsFinishThenRetires() {
        write([Self.effect(sequence: 1)])
        #expect(session.dispatch.notes == ["oninit", "oneffectstart"])
        #expect(session.world.instancesByKey[Self.instanceKey] != nil)

        write([])
        #expect(session.dispatch.notes == ["oninit", "oneffectstart", "oneffectfinish"])
        #expect(session.world.instancesByKey[Self.instanceKey] == nil)
        #expect(session.world.effectScripts.instanceKeys.isEmpty)
    }

    @Test func aLaterRunMakesAFreshInstanceWithItsOwnInit() {
        write([Self.effect(sequence: 1)])
        write([])
        write([Self.effect(sequence: 2)])
        #expect(session.dispatch.notes.filter { $0 == "oninit" }.count == 2)
    }

    @Test func aLoadGivesTheEffectScriptItsStateBackWithoutASecondStart() throws {
        write([Self.effect(sequence: 1)])
        let world = session.world
        func instance() throws -> PapyrusInstance {
            let key = try #require(world.effectScripts.instanceKeys.first)
            let handle = try #require(world.instancesByKey[key])
            return try #require(world.runtime.instance(for: handle))
        }
        try instance().activeState = "burning"
        let snapshot = world.lifecycle.callStates()
        #expect(snapshot.scripts.map(\.effect) == [1])

        // In the running session the instance is still there.
        try instance().activeState = ""
        world.lifecycle.restore(calls: snapshot)
        session.bridge.effectEvents.skipMagicEffectJournal()
        #expect(try instance().activeState == "burning")

        // Without it, the load makes a new instance.
        write([])
        session.worldState.set(ActiveEffectState(effects: [Self.effect(sequence: 1)]), for: .player)
        world.lifecycle.restore(calls: snapshot)
        session.bridge.effectEvents.skipMagicEffectJournal()
        PapyrusWorldFixture.drain(world)
        #expect(try instance().activeState == "burning")
        #expect(session.dispatch.notes == ["oninit", "oneffectstart", "oneffectfinish"])
    }

    @Test func aLoadGivesTheEffectScriptItsRegistrationsBack() throws {
        write([Self.effect(sequence: 1)])
        let world = session.world
        let key = try #require(world.effectScripts.instanceKeys.first)
        world.register(key, for: .sleep)
        world.register(key, for: .timer(.realSingleShot, interval: 5, remaining: 5))
        let saved = world.lifecycle.callStates()
        #expect(saved.registrations.map(\.effect) == [1, 1])

        world.lifecycle.resetSession()
        session.worldState.set(ActiveEffectState(effects: [Self.effect(sequence: 1)]), for: .player)
        world.lifecycle.restore(calls: saved)
        #expect(world.sleepListeners.isEmpty, "the script is not attached yet")
        session.bridge.effectEvents.skipMagicEffectJournal()
        PapyrusWorldFixture.drain(world)
        #expect(world.sleepListeners.count == 1)
        #expect(world.updateTimers.hasTimer(of: .player))
    }

    @Test func twoRunsOfOneEffectHaveTheirOwnInstances() {
        write([Self.effect(sequence: 1), Self.effect(sequence: 2)])
        #expect(session.world.effectScripts.instanceKeys.count == 2)
        write([Self.effect(sequence: 2)])
        #expect(session.world.instancesByKey[Self.instanceKey] == nil)
        #expect(session.world.effectScripts.instanceKeys.count == 1)
        write([])
        #expect(session.dispatch.notes.filter { $0 == "oneffectfinish" }.count == 2)
    }

    /// A zero-duration effect is stored and removed in one step, as the magic runtime
    /// does; each cast still gets its own start and finish.
    @Test func aZeroDurationEffectCastTwiceStartsAndFinishesTwice() {
        for _ in 0 ..< 2 {
            session.worldState.set(
                ActiveEffectState(effects: [Self.effect(sequence: 1)]),
                for: .player
            )
            session.worldState.reset(.activeEffects, for: .player)
        }
        session.bridge.effectEvents.queueMagicEffectEvents()
        PapyrusWorldFixture.drain(session.world)
        for note in ["oninit", "oneffectstart", "oneffectfinish"] {
            #expect(session.dispatch.notes.filter { $0 == note }.count == 2)
        }
        #expect(session.world.effectScripts.instanceKeys.isEmpty)
    }

    @Test func nativesAnswerForTheRunAndTheInstanceIsNotTheActorsScript() throws {
        write([Self.effect(sequence: 1)])
        let world = session.world
        let instance = try #require(world.instancesByKey[Self.instanceKey])
        #expect(world.objectHandle(for: .player) != instance)
        #expect(call("GetTargetActor") == .returned(.object(world.objectHandle(for: .player))))
        #expect(call("GetCasterActor") ==
            .returned(.object(world.objectHandle(for: Self.casterKey))))
        #expect(call("GetBaseObject") ==
            .returned(.object(world.objectHandle(for: Self.effectKey))))
    }

    @Test func dispelRemovesOnlyThisEffect() {
        write([Self.effect(sequence: 1)])
        var removed: [UInt64] = []
        session.bridge.natives.magic.dispelEffects = { _, predicate in
            let doomed = [Self.effect(sequence: 1), Self.effect(sequence: 7)].filter(predicate)
            removed = doomed.map(\.sequence)
            return doomed.count
        }
        #expect(call("Dispel") == .returned(.none))
        #expect(removed == [1])
    }

    @Test func nativesFailWithoutARunningEffect() {
        #expect(PapyrusWorldFixture.isInvalidArguments(call("GetTargetActor")))
    }

    @Test func targetScriptsHearMagicEffectApply() {
        write([Self.effect(sequence: 1)], on: PapyrusNativeReferenceFixture.key(
            PapyrusNativeReferenceFixture.leverID
        ))
        #expect(session.dispatch.notes.first == "lever.apply")
    }

    @Test func associatedSkillNamesTheMagicSkill() {
        let result = registry.invoke(PapyrusWorldFixture.methodCall(
            "MagicEffect", "GetAssociatedSkill",
            receiver: session.world.objectHandle(for: Self.effectKey)
        ))
        // `MagicEffectFixture.data()` names actor value 20 as the magic skill.
        #expect(result == .returned(.string("Destruction")))
    }
}
