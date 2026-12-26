// Moving or turning an actor by script takes the navmesh tilt, clears the look pitch, and keeps
// its heading; other references keep every angle
// (docs/skyrim/actors/actor-tilt.md#when-the-tilt-is-reset).

@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

/// Records where a script placed each actor.
private final class PlacingActorAI: PapyrusActorAIBridge {
    var placed: [ReferenceKey: ReferenceTransformOverride] = [:]

    func placeScriptMoved(_ actor: ReferenceKey, at transform: ReferenceTransformOverride) {
        placed[actor] = transform
    }

    func evaluatePackage(_: ReferenceKey) {}
    func setVehicle(_: ReferenceKey, vehicle _: ReferenceKey?) {}
    func tether(_: ReferenceKey, to _: ReferenceKey) {}
    func playIdle(_: ResolvedFormID, on _: ReferenceKey) -> Bool { false }
    func setPlayerAIDriven(_: Bool) {}
    func linkDependentAnimation(_: ReferenceKey, to _: ReferenceKey, linked _: Bool) {}
    func playIdle(_: ResolvedFormID, on _: ReferenceKey, with _: ReferenceKey) -> Bool { false }
    func isInKillMove(_: ReferenceKey) -> Bool { false }
}

@MainActor
struct PapyrusNativeActorTiltTests {
    @MainActor
    private struct Actor {
        let menus = FakeMenuBridge()
        let actorAI = PlacingActorAI()
        let session: PapyrusWorldFixture.Session
        let registry: PapyrusNativeRegistry
        let key: ReferenceKey

        init() throws {
            let entry = try PapyrusWorldFixture.actorEntry(
                objectID: 0x900, base: 0x50, scripts: [.init("Horse", properties: [])]
            )
            session = PapyrusWorldFixture.session(
                objects: [PapyrusWorldFixture.eventScript("Horse", events: [])],
                entries: [entry]
            )
            session.bridge.ports.menus = menus
            session.bridge.ports.actorAI = actorAI
            registry = PapyrusWorldFixture.registry(for: session)
            key = entry.key
        }

        func call(_ name: String, _ arguments: [PapyrusValue]) -> PapyrusNativeResult {
            registry.invoke(PapyrusWorldFixture.methodCall(
                "ObjectReference", name, receiver: session.world.objectHandle(for: key),
                arguments: arguments
            ))
        }

        func tilt(_ rotation: SIMD3<Float>) {
            session.worldState.set(
                ReferenceTransformOverride(
                    position: .zero, rotation: rotation, scale: 1, tilt: SIMD2(0.4, -0.2)
                ),
                for: key
            )
        }

        var groundTilt: SIMD2<Float>? {
            session.worldState.component(ReferenceTransformOverride.self, for: key)?.tilt
        }

        var rotation: SIMD3<Float>? {
            session.worldState.component(ReferenceTransformOverride.self, for: key)?.rotation
        }
    }

    @Test func setAngleOnAnActorKeepsOnlyTheHeading() throws {
        let actor = try Actor()
        #expect(actor.call("SetAngle", [.float(10), .float(20), .float(90)]) == .returned(.none))
        let rotation = try #require(actor.rotation)
        #expect(rotation.x == 0)
        #expect(rotation.y == 0)
        #expect(abs(rotation.z - .pi / 2) < 1e-5)
        #expect(actor.actorAI.placed[actor.key]?.rotation == rotation)
    }

    @Test func setPositionAndMoveToClearAnActorsTilt() throws {
        let actor = try Actor()
        actor.tilt(SIMD3(0.4, -0.2, 1))
        #expect(actor.call("SetPosition", [.float(5), .float(6), .float(7)]) == .returned(.none))
        #expect(actor.rotation == SIMD3(0, -0.2, 1))
        #expect(actor.groundTilt == .zero)
        actor.tilt(SIMD3(0.4, -0.2, 1))
        let here = actor.session.world.objectHandle(for: actor.key)
        #expect(actor.call("MoveTo", [.object(here)]) == .returned(.none))
        #expect(actor.rotation == SIMD3(0, -0.2, 1))
        #expect(actor.groundTilt == .zero)
    }

    @Test func theWayBackToTheEditorPlacePlacesTheActorToo() throws {
        let actor = try Actor()
        let home = try #require(actor.session.bridge.placement(of: actor.key)).state.transform
        #expect(actor.call("SetPosition", [.float(5), .float(6), .float(7)]) == .returned(.none))
        #expect(actor.call("MoveToMyEditorLocation", []) == .returned(.none))
        #expect(actor.actorAI.placed[actor.key] == home)
    }

    @Test func theBridgeTurnsAnActorAndAnswersTheAnglesWritten() throws {
        let actor = try Actor()
        actor.tilt(SIMD3(0.4, -0.2, 1))
        let bridge = actor.session.bridge
        #expect(bridge.setAngle(actor.key, to: SIMD3(0.3, 0.3, 2)) == SIMD3(0, -0.2, 2))
        #expect(actor.rotation == SIMD3(0, -0.2, 2))
        #expect(bridge.setAngle(.plugin(name: "none.esm", objectID: 1), to: .zero) == nil)
    }

    /// A tilting race takes the navmesh tilt under its new place and heading at once.
    @Test func aScriptMoveTakesTheNavmeshTiltAtOnce() throws {
        let actor = try Actor()
        actor.tilt(SIMD3(0.4, -0.2, 1))
        var asked: [(SIMD3<Float>, Float)] = []
        actor.session.bridge.natives.actor.navmeshTilt = { _, position, heading in
            asked.append((position, heading))
            return SIMD2(0.1, 0.05)
        }
        #expect(actor.call("SetPosition", [.float(5), .float(6), .float(7)]) == .returned(.none))
        #expect(actor.groundTilt == SIMD2(0.1, 0.05))
        #expect(asked.first?.0 == SIMD3(5, 6, 7))
        #expect(asked.first?.1 == 1)
    }

    @Test func setAngleOnAnObjectKeepsEveryAngle() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        #expect(fixture.call("SetAngle", arguments: [.float(90), .float(0), .float(0)])
            == .returned(.none))
        let written = try #require(fixture.session.worldState.component(
            ReferenceTransformOverride.self, for: fixture.key
        ))
        #expect(abs(written.rotation.x - .pi / 2) < 1e-5)
    }

    /// A session without paired animations plays no feed, and the script goes on.
    @Test func aFeedWithoutAnAnimationIsNoError() throws {
        let actor = try Actor()
        #expect(!actor.actorAI.startFeed(.cannibal, by: .player, on: actor.key))
        let target = PapyrusValue.object(actor.session.world.objectHandle(for: actor.key))
        #expect(actor.registry.invoke(PapyrusWorldFixture.methodCall(
            "Actor", "StartCannibal", receiver: actor.session.world.objectHandle(for: .player),
            arguments: [target]
        )) == .returned(.none))
    }
}
