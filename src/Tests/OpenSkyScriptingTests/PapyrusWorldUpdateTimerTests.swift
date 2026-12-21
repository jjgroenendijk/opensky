// Update timers and the `Form` natives: single and repeating cadence, one timer over
// another, interval clamping, shared timers, and bytecode dispatch.
// Cadence uses the registry's rule: the first `n` with
// `Double(n) * fixedStepSeconds >= interval`.

@testable import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusWorldUpdateTimerTests {
    private let step = 1.0 / 30.0

    @Test func singleShotFiresOnceAtTheDueStepAndNeverAgain() throws {
        let session = try PapyrusUpdateTimerFixture.session()
        PapyrusUpdateTimerFixture.invoke(
            session, "RegisterForSingleUpdate", interval: 0.1
        )
        let due = PapyrusUpdateTimerFixture.dueStep(
            interval: 0.1, stepSeconds: step
        )
        for stepIndex in 1 ... due {
            _ = session.world.scriptEvents.stepFixed()
            let expected = stepIndex == due ? 1 : 0
            #expect(
                PapyrusUpdateTimerFixture.updateNotes(session).count == expected
            )
        }
        for _ in 0 ..< 30 {
            _ = session.world.scriptEvents.stepFixed()
        }
        #expect(PapyrusUpdateTimerFixture.updateNotes(session).count == 1)
        #expect(session.world.updateTimers.pendingCount == 0)
    }

    @Test func repeatingFiresAtItsCadenceOverManySteps() throws {
        let session = try PapyrusUpdateTimerFixture.session()
        // Float(0.05) is due on step 2 at a 1/30 step, so the cadence is one
        // fire every two steps.
        PapyrusUpdateTimerFixture.invoke(
            session, "RegisterForUpdate", interval: 0.05
        )
        for stepIndex in 1 ... 10 {
            _ = session.world.scriptEvents.stepFixed()
            #expect(
                PapyrusUpdateTimerFixture.updateNotes(session).count
                    == stepIndex / 2
            )
        }
        // The slot stays armed: repeating never clears itself.
        #expect(session.world.updateTimers.pendingCount == 1)
    }

    /// The first call decides the kind; a later call of the other kind only changes the
    /// interval, counted from now.
    @Test func aRepeatingTimerKeepsRepeatingAfterASingleRegistration() throws {
        let session = try PapyrusUpdateTimerFixture.session()
        PapyrusUpdateTimerFixture.invoke(session, "RegisterForUpdate", interval: 100)
        PapyrusUpdateTimerFixture.invoke(session, "RegisterForSingleUpdate", interval: 0.05)
        #expect(session.world.updateTimers.pendingCount == 1)
        for _ in 0 ..< 6 {
            _ = session.world.scriptEvents.stepFixed()
        }
        #expect(PapyrusUpdateTimerFixture.updateNotes(session).count == 3)
        #expect(session.world.updateTimers.pendingCount == 1)
    }

    @Test func aSingleTimerFiresOnceAfterARepeatingRegistration() throws {
        let session = try PapyrusUpdateTimerFixture.session()
        PapyrusUpdateTimerFixture.invoke(session, "RegisterForSingleUpdate", interval: 100)
        PapyrusUpdateTimerFixture.invoke(session, "RegisterForUpdate", interval: 0.05)
        for _ in 0 ..< 6 {
            _ = session.world.scriptEvents.stepFixed()
        }
        #expect(PapyrusUpdateTimerFixture.updateNotes(session).count == 1)
        #expect(session.world.updateTimers.pendingCount == 0)
    }

    @Test func gameTimeTimersKeepTheirKindToo() {
        let key = PapyrusUpdateTimerFixture.instanceKey
        var registry = PapyrusUpdateTimerRegistry()
        registry.register(key: key, slot: .gameTimeSingleShot, interval: 5)
        registry.register(key: key, slot: .gameTimeRepeating, interval: 3)
        let states = registry.states(for: [key], stepSeconds: step)
        #expect(states.map(\.slot) == [.gameTimeSingleShot])
        #expect(states.map(\.interval) == [3])
    }

    /// A step is a thousandth of a day, 0.024 hours.
    @Test func aGameTimeIntervalIsCutToWholeSteps() {
        #expect(abs(PapyrusWaitRules.updateIntervalGameHours(1) - 0.984) < 1e-9)
        #expect(PapyrusWaitRules.updateIntervalGameHours(3) == 3)
        #expect(PapyrusWaitRules.updateIntervalGameHours(0.02) == 0)
        #expect(PapyrusWaitRules.updateIntervalGameHours(-1) == 0)
    }

    @Test func nonPositiveAndNonFiniteIntervalsClampToTheNextStep() throws {
        let session = try PapyrusUpdateTimerFixture.session()
        PapyrusUpdateTimerFixture.invoke(session, "RegisterForUpdate", interval: 0)
        for stepIndex in 1 ... 4 {
            _ = session.world.scriptEvents.stepFixed()
            // Once per step, never more: no endless loop inside one step.
            #expect(PapyrusUpdateTimerFixture.updateNotes(session).count == stepIndex)
        }
        PapyrusUpdateTimerFixture.invoke(session, "UnregisterForUpdate")
        for (index, interval) in [Float(-5), Float.nan].enumerated() {
            PapyrusUpdateTimerFixture.invoke(
                session, "RegisterForSingleUpdate", interval: interval
            )
            for _ in 0 ..< 2 {
                _ = session.world.scriptEvents.stepFixed()
                #expect(PapyrusUpdateTimerFixture.updateNotes(session).count == 5 + index)
            }
        }
    }

    @Test func scriptsOnOneObjectShareOneTimer() throws {
        let entry = try PapyrusWorldFixture.referenceEntry(
            objectID: PapyrusUpdateTimerFixture.refID,
            scripts: [
                VMADFixture.Script("AScript", properties: []),
                VMADFixture.Script("BScript", properties: [])
            ]
        )
        let session = PapyrusWorldFixture.session(
            objects: [
                PapyrusUpdateTimerFixture.timerScript("AScript"),
                PapyrusUpdateTimerFixture.timerScript("BScript")
            ],
            entries: [entry]
        )
        PapyrusWorldFixture.drain(session.world)
        let aKey = PapyrusWorldFixture.key(
            objectID: PapyrusUpdateTimerFixture.refID, script: "AScript"
        )
        let bKey = PapyrusWorldFixture.key(
            objectID: PapyrusUpdateTimerFixture.refID, script: "BScript"
        )
        guard
            let aHandle = session.world.instancesByKey[aKey],
            let bHandle = session.world.instancesByKey[bKey]
        else {
            Issue.record("Fixture instances missing")
            return
        }
        // B registers first, so the timer is B's and A's call only changes it. It fires
        // once: B hears it first, then its sibling.
        session.world.registerUpdateTimer(
            handle: bHandle, slot: .realSingleShot, interval: 0
        )
        session.world.registerUpdateTimer(
            handle: aHandle, slot: .realSingleShot, interval: 0
        )
        _ = session.world.scriptEvents.stepFixed()
        #expect(PapyrusUpdateTimerFixture.updateNotes(session) == [
            "bscript.onupdate", "ascript.onupdate"
        ])

        session.world.registerUpdateTimer(
            handle: bHandle, slot: .realRepeating, interval: 0
        )
        session.world.unregisterUpdateTimers(handle: aHandle, family: .real)
        #expect(session.world.updateTimers.pendingCount == 0)
    }

    @Test func aScriptExtendingFormReachesTheNativesThroughItsChain() throws {
        // `SelfTimer extends Form`; its `OnInit` is the single instruction a
        // compiler emits for `Self.RegisterForSingleUpdate(0.0)`. Resolution
        // walks the chain to Form's native declaration and dispatches under
        // scriptName "Form", where the natives are registered.
        let onInit = PexFixture.runtimeFunction(instructions: [
            PapyrusTestSupport.instruction(
                .callMethod,
                .identifier("RegisterForSingleUpdate"),
                .identifier("self"),
                .identifier("::nonevar"),
                .integer(1),
                .float(0)
            )
        ])
        let script = PexFixture.runtimeObject(
            name: "SelfTimer",
            parent: "Form",
            states: [PapyrusTestSupport.state(functions: [
                ("OnInit", onInit),
                (
                    "OnUpdate",
                    PapyrusWorldFixture.probeBody(note: "selftimer.onupdate")
                )
            ])]
        )
        let entry = try PapyrusWorldFixture.referenceEntry(
            objectID: 0x611,
            scripts: [VMADFixture.Script("SelfTimer", properties: [])]
        )
        let session = PapyrusWorldFixture.session(
            objects: [PapyrusUpdateTimerFixture.formScript(), script],
            entries: [entry]
        )
        // The drain dispatches OnInit (which registers the timer), then the
        // next step fires OnUpdate; both settle before the queue is quiet.
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes == ["selftimer.onupdate"])
        #expect(session.world.updateTimers.pendingCount == 0)
    }

    /// The game relays an update to every script on the form that handles it.
    @Test func anUpdateReachesEverySiblingScriptThatHandlesIt() throws {
        let sibling = "SiblingScript"
        let entry = try PapyrusWorldFixture.referenceEntry(
            objectID: PapyrusUpdateTimerFixture.refID,
            scripts: [
                VMADFixture.Script(PapyrusUpdateTimerFixture.scriptName, properties: []),
                VMADFixture.Script(sibling, properties: [])
            ]
        )
        let session = PapyrusWorldFixture.session(
            objects: [
                PapyrusUpdateTimerFixture.timerScript(),
                PapyrusUpdateTimerFixture.timerScript(sibling)
            ],
            entries: [entry]
        )
        PapyrusWorldFixture.drain(session.world)

        PapyrusUpdateTimerFixture.invoke(session, "RegisterForSingleUpdate", interval: 0.05)
        for _ in 0 ..< 3 {
            _ = session.world.scriptEvents.stepFixed()
        }

        let notes = PapyrusUpdateTimerFixture.updateNotes(session)
        #expect(notes.count == 2)
        #expect(Set(notes) == [
            "\(PapyrusRuntime.key(PapyrusUpdateTimerFixture.scriptName)).onupdate",
            "\(PapyrusRuntime.key(sibling)).onupdate"
        ])
    }
}
