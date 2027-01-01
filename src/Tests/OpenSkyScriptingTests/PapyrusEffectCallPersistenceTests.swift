// A waiting call of a magic effect script, and the variables that name such a script, across a
// save and a load.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
import OpenSkyMagicInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusEffectCallPersistenceTests {
    private let fixture: PapyrusMagicEffectScriptTests
    private var world: PapyrusWorldRuntime {
        fixture.session.world
    }

    init() throws {
        fixture = try PapyrusMagicEffectScriptTests(
            startBody: PapyrusWorldFixture.probeBody(note: "woke", waitSeconds: 3)
        )
    }

    private func setEffects(_ effects: [ActiveEffect]) {
        fixture.session.worldState.set(ActiveEffectState(effects: effects), for: .player)
    }

    /// Starts the effect, whose start event then waits, and saves.
    private func savedWait(mark: Bool = false) throws -> PapyrusCallSnapshot {
        fixture.write([PapyrusMagicEffectScriptTests.effect(sequence: 4)])
        if mark {
            let handle = try #require(world.instancesByKey[
                PapyrusMagicEffectScriptTests.instanceKey
            ])
            let instance = try #require(world.runtime.instance(for: handle))
            #expect(instance.setValue(
                .object(handle), named: "me",
                declaredBy: PapyrusMagicEffectScriptTests.effectScript
            ))
        }
        return world.callStates()
    }

    private func load(_ snapshot: PapyrusCallSnapshot, effects: [ActiveEffect]) {
        world.lifecycle.resetSession()
        setEffects(effects)
        world.lifecycle.restore(calls: snapshot)
        fixture.session.bridge.effectEvents.skipMagicEffectJournal()
        for _ in 0 ..< 120 {
            world.scriptEvents.stepFixed()
        }
    }

    @Test func aWaitingCallOfAnEffectScriptGoesOnAfterALoad() throws {
        let saved = try savedWait()
        let call = try #require(saved.calls.first)
        #expect(call.owner?.effectRun == 4, "a save names the effect by its number on the actor")
        #expect(call.frames.first?.instance?.effectRun == 4)

        load(saved, effects: [PapyrusMagicEffectScriptTests.effect(sequence: 4)])
        #expect(fixture.session.dispatch.notes == ["oninit", "woke"])
        #expect(world.skips.counts[.unrestorableSaveCall] == nil)
    }

    @Test func aVariableNamesTheSameEffectAgain() throws {
        let saved = try savedWait(mark: true)
        load(saved, effects: [PapyrusMagicEffectScriptTests.effect(sequence: 4)])
        let key = try #require(world.effectScripts.instanceKeys.first)
        let handle = try #require(world.instancesByKey[key])
        let instance = try #require(world.runtime.instance(for: handle))
        #expect(instance.value(
            named: "me", declaredBy: PapyrusMagicEffectScriptTests.effectScript
        ) == .object(handle))
    }

    @Test func theScriptOfAnEffectThatDoesNotComeBackIsGone() throws {
        try load(savedWait(), effects: [])
        #expect(world.effectScripts.instanceKeys.isEmpty)
        #expect(!world.instancesByKey.keys.contains { $0.effectRun != nil })
        #expect(world.heldEffectScripts.unbound.isEmpty)
    }
}
