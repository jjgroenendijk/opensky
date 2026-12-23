// A `Reset` whose fade a save interrupts, and an actor that comes back by time: both live
// again where the body lies.

import OpenSkyActorsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusActorWaitingResetTests {
    private static let body = SIMD3<Float>(500, 600, 70)
    private let session: PapyrusWorldFixture.Session
    private let registry: PapyrusNativeRegistry
    private let trapWorld = FakeTrapWorld()
    private let key: ReferenceKey
    private let target: ReferenceKey
    private var bridge: PapyrusWorldStateBridge {
        session.bridge
    }

    init() throws {
        let actor = try PapyrusWorldFixture.actorEntry(
            objectID: 0x900, base: 0x50, scripts: [.init("Bandit", properties: [])]
        )
        let other = try PapyrusWorldFixture.actorEntry(
            objectID: 0x901, base: 0x50, scripts: [.init("Bandit", properties: [])]
        )
        session = PapyrusWorldFixture.session(
            objects: [PapyrusWorldFixture.eventScript("Bandit", events: [])],
            entries: [actor, other]
        )
        registry = PapyrusWorldFixture.registry(for: session)
        session.bridge.ports.trapWorld = trapWorld
        key = actor.key
        target = other.key
        session.worldState.set(
            ActorDeathState(isDead: true, restingTransform: ReferenceTransformOverride(
                position: Self.body, rotation: .zero
            )),
            for: key
        )
    }

    private func resetToTarget() {
        _ = registry.invoke(PapyrusWorldFixture.methodCall(
            "ObjectReference", "Reset", receiver: session.world.objectHandle(for: key),
            arguments: [.object(session.world.objectHandle(for: target))]
        ))
    }

    private var share: Float? {
        bridge.scriptedState(of: key).value(PapyrusWorldStateBridge.ActorValueCalls.waitingReset)
    }

    private var isDead: Bool {
        session.worldState.component(ActorDeathState.self, for: key)?.isDead == true
    }

    private var position: SIMD3<Float>? {
        session.worldState.component(ReferenceTransformOverride.self, for: key)?.position
    }

    /// The target is not in the save, so the body stands up where it lies.
    @Test func aSaveKeepsTheWaitingResetAndLosesItsTarget() {
        var finish: (() -> Void)?
        var resumed: [ReferenceKey: Float]?
        bridge.natives.actor.fadeOutBody = { _, _, end in
            finish = end
            return true
        }
        bridge.natives.actor.fadedShares = { [key, target] in [key: 0.4, target: 0.7] }
        bridge.natives.actor.replaceFades = { resumed = $0 }
        resetToTarget()
        #expect(share == 0)
        bridge.storeWaitingResets()
        #expect(share == 0.4)
        bridge.resumeWaitingResets()
        #expect(resumed == [key: 0.4], "a body that fades for another reason has no reset")

        bridge.finishWaitingReset(key)
        #expect(share == nil)
        #expect(!isDead)
        #expect(position == Self.body)
        #expect(finish != nil)
    }

    @Test func aFinishedFadeLeavesNothingForASave() throws {
        var finish: (() -> Void)?
        bridge.natives.actor.fadeOutBody = { _, _, end in
            finish = end
            return true
        }
        resetToTarget()
        let end = try #require(finish)
        end()
        #expect(share == nil)
        #expect(!isDead)
        // Without a fade there is nothing to note.
        bridge.storeWaitingResets()
        #expect(share == nil)
    }

    /// The body moved after its death, so the stored transform is not where it lies.
    @Test func aRespawnedActorStandsWhereItsBodyLies() {
        bridge.respawnActor(key)
        #expect(!isDead)
        #expect(position == Self.body)
        #expect(session.worldState.component(ReferenceRelocation.self, for: key) == nil)
    }

    @Test func aBodyOutsideTheLoadedAreaTakesItsRestingPlaceToo() throws {
        let away = try PapyrusWorldFixture.actorEntry(
            objectID: 0x902, base: 0x50, scripts: [], isPersistent: true
        )
        session.references.pluginPlacements[away.key] = PluginPlacement(
            entry: away, home: .interior(FormID(0x700))
        )
        session.worldState.set(
            ActorDeathState(isDead: true, restingTransform: ReferenceTransformOverride(
                position: Self.body, rotation: .zero
            )),
            for: away.key
        )
        bridge.respawnActor(away.key)
        let store = session.worldState
        #expect(store.component(ActorDeathState.self, for: away.key) == nil)
        #expect(
            store.component(ReferenceTransformOverride.self, for: away.key)?.position == Self.body
        )
    }

    @Test func aStartsDeadBodyStaysDeadAfterItsFade() throws {
        let entry = try PapyrusWorldFixture.actorEntry(
            objectID: 0x903, base: 0x50, scripts: [], isPersistent: true
        )
        var placed = try #require(entry.placedActor)
        placed.startsDead = true
        session.references.pluginPlacements[entry.key] = PluginPlacement(
            entry: RuntimeReferenceEntry(
                key: entry.key, formID: entry.formID, isPersistent: true, record: .actor(placed)
            ),
            home: .interior(FormID(0x700))
        )
        session.worldState.set(ActorDeathState(isDead: true), for: entry.key)
        bridge.finishWaitingReset(entry.key)
        #expect(
            session.worldState.component(ActorDeathState.self, for: entry.key)?.isDead == true
        )
    }
}
