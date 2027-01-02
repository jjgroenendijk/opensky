// A mod's response files rename an event: the engine parts hear the vanilla name, and the
// idles and scripts the graph's own.

@testable import OpenSkyActorAdapters
import OpenSkyFormatsESM
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct ActorResponseEventTests {
    private let host = ActorHost()
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)

    private func rename(_ changes: [String: String?]) {
        let idles = FakeIdlePort.standing()
        idles.eventChangesResult = changes
        idles.endKillMoveHoldResult = .notHeld
        host.fakeIdleWorld.idles = idles
        host.fakeIdles.eventChangesResult = changes
    }

    @Test func theEnginePartsHearTheVanillaNameOfARenamedEvent() {
        rename(["mydone": "ActivationDone", "activationdone": nil])
        let events = ActorGraphGraphEventsAdapter(game: host, state: ActorGraphPartState())
        events.actorGraphFired("ActivationDone", from: Self.actor)
        #expect(host.fakeStreamer.actors.noteActivationDoneCalls.isEmpty)
        events.actorGraphFired("MyDone", from: Self.actor)
        #expect(host.fakeStreamer.actors.noteActivationDoneCalls == [Self.actor])
        #expect(host.fakeDragonFlight.handleCalls.map(\.name) == ["ActivationDone"])
        #expect(host.fakeIdleWorld.handleFurnitureEventCalls.map(\.name)
            == ["ActivationDone", "MyDone"])
    }

    @Test func aRenamedGetUpEndFinishesTheRise() {
        rename(["myend": "GetUpEnd"])
        let graphs = ActorGraphWorldAdapter(game: host, stage: nil)
        graphs.actorGraphFired("Other", from: Self.actor)
        #expect(host.fakeRagdoll.finishRiseCalls.isEmpty)
        graphs.actorGraphFired("MyEnd", from: Self.actor)
        #expect(host.fakeRagdoll.finishRiseCalls == [Self.actor])
    }

    @Test func aRenamedDecapitateCutsTheHead() {
        rename(["mycut": "Decapitate", "decapitate": nil])
        let vehicles = VehicleWorldAdapter(game: host, stage: nil)
        vehicles.handleBodyEvent("Decapitate", from: Self.actor)
        #expect(host.fakeRagdoll.decapitateCalls.isEmpty)
        vehicles.handleBodyEvent("MyCut", from: Self.actor)
        #expect(host.fakeRagdoll.decapitateCalls == [Self.actor])
    }

    @Test func theFurnitureExitAsksUnderTheListedName() {
        rename(["mygetup": "idleChairGetUp", "idlechairgetup": nil])
        IdleWorldAdapter(game: host, stage: nil)
            .handleFurnitureEvent("IdleFurnitureExit", from: Self.actor)
        #expect(host.fakeIdles.respondToFurnitureEventCalls.map(\.name) == ["mygetup"])
    }

    /// The files are for actors, so a door's event keeps its name.
    @Test func onlyAnActorsAnnotationIsRenamed() throws {
        rename(["mylook": "HeadTrackingOff"])
        let events = AnimationEventWorldAdapter(game: host)
        #expect(events.engineEvent("MyLook", from: .player) == "HeadTrackingOff")
        #expect(events.engineEvent("MyLook", from: Self.actor) == "MyLook")
        let entry = try PackageRuntimeFixture.residentActor(0x600, base: 0x700)
        host.fakeStreamer.referenceEntryKeyResult = entry
        #expect(events.engineEvent("MyLook", from: entry.key) == "HeadTrackingOff")
    }

    @Test func aMountsBreathEventIsRenamedToo() {
        rename(["mybreath": "Voice_SpellFire_Event"])
        let mounts = MountWorldAdapter(game: host, stage: nil)
        #expect(mounts.mountEngineEvent("MyBreath", from: Self.actor) == "Voice_SpellFire_Event")
    }
}
