// A magic effect script lives only while its effect acts: an effect that falls asleep, or
// waits for a stronger one, ends its script, and a wake starts a new one.

import OpenSkyFormatsESM
import OpenSkyMagicInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

extension PapyrusMagicEffectScriptTests {
    private static let start = ["oninit", "oneffectstart"]

    /// A peak effect with the keyword all of them share.
    private static func peak(sequence: UInt64, magnitude: Float) -> ActiveEffect {
        ActiveEffect(
            sequence: sequence,
            source: ActiveEffectSource(kind: .spell, record: effectKey),
            effect: effectKey,
            mode: .modifier,
            isDetrimental: false,
            duration: 5,
            values: [ActiveEffectValue(index: 40, magnitude: magnitude)],
            stackKeyword: ReferenceKey.plugin(name: "base.esm", objectID: 0x900)
        )
    }

    @Test func anEffectAddedAsleepStartsItsScriptOnlyWhenItWakes() {
        let awake = Self.effect(sequence: 1)
        write([awake.suspended(true)])
        #expect(session.dispatch.notes.isEmpty)
        #expect(session.world.effectScripts.instanceKeys.isEmpty)

        write([awake])
        #expect(session.dispatch.notes == Self.start)
    }

    @Test func eachSleepEndsTheScriptAndEachWakeMakesANewInstance() {
        let awake = Self.effect(sequence: 1)
        write([awake])
        write([awake.suspended(true)])
        #expect(session.dispatch.notes == Self.start + ["oneffectfinish"])
        #expect(session.world.effectScripts.instanceKeys.isEmpty)

        write([awake])
        #expect(session.dispatch.notes == Self.start + ["oneffectfinish"] + Self.start)
        #expect(session.world.effectScripts.instanceKeys.count == 1)
        #expect(session.world.instancesByKey[Self.instanceKey] == nil)
    }

    @Test func anEffectThatEndsAsleepSendsNoFinish() {
        write([Self.effect(sequence: 1).suspended(true)])
        write([])
        #expect(session.dispatch.notes.isEmpty)
    }

    @Test func aTargetHearsOfAnEffectAddedAsleepAndNotOfItsWake() {
        let lever = PapyrusNativeReferenceFixture.key(PapyrusNativeReferenceFixture.leverID)
        let awake = Self.effect(sequence: 1)
        write([awake.suspended(true)], on: lever)
        #expect(session.dispatch.notes == ["lever.apply"])
        write([awake], on: lever)
        #expect(session.dispatch.notes.filter { $0 == "lever.apply" }.count == 1)
    }

    @Test func aLoadGivesASleepingEffectNoScript() {
        session.worldState.set(
            ActiveEffectState(effects: [Self.effect(sequence: 1).suspended(true)]), for: .player
        )
        session.bridge.effectEvents.skipMagicEffectJournal()
        PapyrusWorldFixture.drain(session.world)
        #expect(session.world.effectScripts.instanceKeys.isEmpty)

        write([Self.effect(sequence: 1)])
        #expect(session.dispatch.notes == Self.start)
    }

    @Test func aWeakerPeakEffectHasNoScriptWhileItWaits() {
        let weak = Self.peak(sequence: 1, magnitude: 10)
        let strong = Self.peak(sequence: 2, magnitude: 20)
        write([weak])
        write([weak, strong])
        #expect(session.dispatch.notes.filter { $0 == "oneffectstart" }.count == 2)
        #expect(session.dispatch.notes.filter { $0 == "oneffectfinish" }.count == 1)

        write([weak, strong.suspended(true)])
        #expect(session.dispatch.notes.filter { $0 == "oneffectstart" }.count == 3)
        #expect(session.dispatch.notes.filter { $0 == "oneffectfinish" }.count == 2)
    }
}
