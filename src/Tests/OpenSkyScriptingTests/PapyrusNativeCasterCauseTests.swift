// `SetActorCause`, `InterruptCast`, `PlayGamebryoAnimation`, `UsingGamepad`, and
// `ShakeController`
// (docs/skyrim/scripting/papyrus-world-reads.md#casters-causes-controllers-and-gamebryo-sequences).

import Foundation
import OpenSkyFormatsESM
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
private final class FakeController: PapyrusControllerBridge {
    var usingGamepad = true
    var shakes: [Shake] = []

    struct Shake: Hashable {
        let small: Float
        let big: Float
        let duration: Float
    }

    func shakeController(small: Float, big: Float, duration: Float) {
        shakes.append(Shake(small: small, big: big, duration: duration))
    }
}

@MainActor
struct PapyrusNativeCasterCauseTests {
    private typealias Fixture = PapyrusNativeReferenceFixture

    @Test func anActorCauseKeepsTheActorWhereItStood() throws {
        let fixture = try Fixture.make()
        #expect(fixture.call("SetActorCause", arguments: [.object(fixture.receiver)])
            == .returned(.none))
        let store = fixture.session.bridge.worldState
        let cause = store.component(ReferenceActorCause.self, for: fixture.key)
        #expect(cause?.actor == fixture.key)
        #expect(cause?.position == SIMD3(1, 2, 3))
        #expect(fixture.session.bridge.actorCause(of: fixture.key) == fixture.key)
        fixture.session.bridge.setActorCause(.player, on: fixture.key)
        #expect(fixture.session.bridge.actorCause(of: fixture.key) == .player)
        _ = fixture.call("SetActorCause", arguments: [.none])
        #expect(fixture.session.bridge.actorCause(of: fixture.key) == nil)
    }

    /// A hazard is no reference of a cell, so its cause stays out of the save.
    @Test func theCauseOfAHazardIsNotStoredInTheWorldState() throws {
        let bridge = try Fixture.make().session.bridge
        let hazard = ReferenceKey.generated(0x8000_0000_0000_0001)
        bridge.setActorCause(.player, on: hazard)
        #expect(bridge.actorCause(of: hazard) == .player)
        #expect(bridge.worldState.component(ReferenceActorCause.self, for: hazard) == nil)
        bridge.setActorCause(nil, on: hazard)
        #expect(bridge.actorCause(of: hazard) == nil)
    }

    @Test func interruptCastReachesTheVoice() throws {
        let fixture = try Fixture.make()
        #expect(fixture.call("InterruptCast") == .returned(.none))
        var interrupted: [ReferenceKey] = []
        fixture.session.bridge.natives.magic.interruptVoice = {
            interrupted.append($0)
            return true
        }
        #expect(fixture.call("InterruptCast") == .returned(.none))
        #expect(interrupted == [fixture.key])
    }

    @Test func aGamebryoSequencePlaysOnTheReferencesOwnMesh() throws {
        let fixture = try Fixture.make()
        let meshes = FakeObjectAnimation()
        fixture.session.bridge.ports.objectAnimation = meshes
        let play = {
            fixture.call(
                "PlayGamebryoAnimation", arguments: [.string("Open"), .boolean(true), .float(0.5)],
                returnType: .boolean
            )
        }
        #expect(play() == .returned(.boolean(true)))
        #expect(meshes.sequences.first?.name == "Open")
        #expect(meshes.sequences.first?.startOver == true)
        #expect(meshes.sequences.first?.easeIn == 0.5)
        meshes.sequencePlay = .noSequence
        guard case let .failed(failure) = play() else {
            Issue.record("a missing sequence is an error")
            return
        }
        #expect(failure.answersDefault, "the script gets false")
    }

    @Test func theGamepadNativesReachTheController() throws {
        let fixture = try Fixture.make()
        let controller = FakeController()
        fixture.session.bridge.ports.controller = controller
        let gamepad = PapyrusNativeCall(
            kind: .staticFunction, scriptName: "Game", functionName: "UsingGamepad",
            receiver: nil, arguments: [], returnType: .boolean
        )
        #expect(fixture.registry.invoke(gamepad) == .returned(.boolean(true)))
        controller.usingGamepad = false
        #expect(fixture.registry.invoke(gamepad) == .returned(.boolean(false)))
        _ = fixture.registry.invoke(PapyrusNativeCall(
            kind: .staticFunction, scriptName: "Game", functionName: "ShakeController",
            receiver: nil, arguments: [.float(0.25), .float(0.75), .float(2)], returnType: .none
        ))
        #expect(controller.shakes == [FakeController.Shake(small: 0.25, big: 0.75, duration: 2)])
    }
}
