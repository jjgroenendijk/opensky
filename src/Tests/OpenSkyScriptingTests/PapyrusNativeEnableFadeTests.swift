// What `Enable` and `Disable` write when they fade, and what a save keeps of it:
// docs/skyrim/scripting/papyrus-activation.md#enable-and-disable.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsPEX
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusNativeEnableFadeTests {
    /// The fades of a session, as the app keeps them.
    private final class Fades {
        var value = ObjectFades()
        var resumed: [ReferenceKey] = []
    }

    private let fixture: PapyrusNativeReferenceFixture
    private let fades = Fades()
    private var bridge: PapyrusWorldStateBridge {
        fixture.session.bridge
    }

    init() throws {
        let disable = PexFixture.runtimeFunction(instructions: [PapyrusTestSupport.instruction(
            .callMethod, .identifier("Disable"), .identifier("self"),
            .identifier("::nonevar"), .integer(1), .boolean(true)
        )])
        fixture = try PapyrusNativeReferenceFixture.make(events: [("OnActivate", disable)])
        let fades = fades
        fixture.session.bridge.natives.objectFade.start = { key, fadesIn, call in
            fades.value.start(key, fadesIn: fadesIn, from: fadesIn ? 0 : 1, call: call)
        }
        fixture.session.bridge.natives.objectFade.fadesIn = { fades.value.fadesIn($0) }
        fixture.session.bridge.natives.objectFade.cancel = { fades.value.cancel($0) }
        fixture.session.bridge.natives.objectFade.replace = { fades.resumed = $0 }
    }

    private var isDisabled: PapyrusNativeResult {
        fixture.call("IsDisabled", returnType: .boolean)
    }

    private var isMarked: Bool {
        fixture.session.worldState.component(ReferenceFadeState.self, for: fixture.key) != nil
    }

    private static func isWaiting(_ result: PapyrusNativeResult) -> Bool {
        if case .suspended(.external) = result {
            true
        } else {
            false
        }
    }

    @Test func disableWaitsAndDisablesAtTheEnd() {
        #expect(Self.isWaiting(fixture.call("Disable", arguments: [.boolean(true)])))
        #expect(isDisabled == .returned(.boolean(false)))
        #expect(isMarked)
        bridge.finishFade(of: fixture.key, isShown: false)
        #expect(isDisabled == .returned(.boolean(true)))
        #expect(!isMarked)
    }

    @Test func enableEnablesAtTheStart() {
        #expect(fixture.call("Disable") == .returned(.none))
        #expect(Self.isWaiting(fixture.call("Enable", arguments: [.boolean(true)])))
        #expect(isDisabled == .returned(.boolean(false)))
        #expect(isMarked)
        bridge.finishFade(of: fixture.key, isShown: true)
        #expect(isDisabled == .returned(.boolean(false)))
        #expect(!isMarked)
    }

    @Test func theNoWaitFormsReturnAtOnce() {
        #expect(fixture.call("DisableNoWait", arguments: [.boolean(true)]) == .returned(.none))
        #expect(fades.value.fadesIn(fixture.key) == false)
        #expect(fixture.call("EnableNoWait", arguments: [.boolean(true)]) == .returned(.none))
        #expect(fades.value.fadesIn(fixture.key) == true)
    }

    @Test func aCallForThePresentStateDoesNothing() {
        #expect(fixture.call("Enable", arguments: [.boolean(true)]) == .returned(.none))
        #expect(fades.value.isEmpty)
        #expect(!isMarked)
    }

    @Test func aCallWithoutAFadeEndsTheRunningOne() {
        _ = fixture.call("Disable", arguments: [.boolean(true)])
        #expect(fixture.call("Enable") == .returned(.none))
        #expect(fades.value.fadesIn(fixture.key) == nil)
        #expect(!isMarked)
        #expect(isDisabled == .returned(.boolean(false)))
        _ = fixture.call("Disable", arguments: [.boolean(true)])
        #expect(fixture.call("Delete") == .returned(.none))
        #expect(fades.value.fadesIn(fixture.key) == nil)
    }

    @Test func aSaveKeepsTheWaitingCallAndTheDisable() throws {
        let world = fixture.session.world
        world.enqueue(PapyrusScriptEvent(
            target: PapyrusWorldFixture.key(
                objectID: PapyrusNativeReferenceFixture.leverID, script: "Lever"
            ),
            functionName: "OnActivate", arguments: []
        ))
        world.scriptEvents.stepFixed()
        let token = try #require(world.fadeWaits.first)
        let call = try #require(world.callStates().calls.first)
        #expect(call.wake == .realSeconds(5, answer: nil))

        bridge.resumeWaitingResets()
        #expect(fades.resumed == [fixture.key])
        bridge.finishFade(of: fixture.key, isShown: false)
        bridge.finishFadeWait(token)
        world.scriptEvents.stepFixed()
        #expect(world.fadeWaits.isEmpty)
        #expect(world.callStates().calls.isEmpty)
        #expect(isDisabled == .returned(.boolean(true)))
        bridge.resumeWaitingResets()
        #expect(fades.resumed.isEmpty)
    }
}
