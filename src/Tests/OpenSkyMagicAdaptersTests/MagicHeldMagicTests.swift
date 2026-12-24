// The held magic part holds, throws, and lights actors, and places hazards.

import Foundation
import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagic
@testable import OpenSkyMagicAdapters
import OpenSkyMagicInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct MagicHeldMagicTests {
    private let host = MagicHost()
    private var adapter: MagicWorldAdapter {
        MagicWorldAdapter(game: host)
    }

    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let moved = ReferenceTransformOverride(
        position: SIMD3(100, 0, 0), rotation: .zero, scale: 1
    )

    init() {
        host.fakeCombat.meleeAttackerValue = MeleeAttacker(key: .player, feet: .zero, facing: 0)
    }

    @Test func livingActorsAreFoundAroundAMovedNPC() {
        host.fakeStreamer.actors.npcTransformResult = Self.moved
        #expect(adapter.livingActors(near: Self.actor, radius: 150) == [.player])
        #expect(adapter.livingActors(near: Self.actor, radius: 50).isEmpty)
        #expect(adapter.livingActors(near: .player, radius: 150).isEmpty)
    }

    @Test func raceAndEatingGoThroughTheirPorts() {
        host.fakeMenuWorld.setRaceResult = true
        #expect(adapter.changeRace(of: Self.actor, to: FormID(0x50)))
        #expect(host.fakeMenuWorld.setRaceCalls.map(\.race) == [FormID(0x50)])
        adapter.markEaten(Self.actor)
    }

    @Test func aBodyThrownByThePlayerIsMarkedForItsImpact() {
        let impulses = FakeImpulseRuntimePort()
        host.fakeCombat.impulses = impulses
        adapter.markThrownByPlayer(Self.actor)
        #expect(impulses.markThrownByPlayerCalls == [Self.actor])
    }

    @Test func aLetGoActorIsSetDownAndReleased() {
        host.fakeStreamer.actors.npcTransformResult = Self.moved
        let adapter = adapter
        adapter.state.grabbedActors = [Self.actor]
        adapter.holdActor(Self.actor, at: nil)
        #expect(host.fakeStreamer.actors.steerRiddenActorCalls.count == 1)
        #expect(host.fakeStreamer.actors.releaseRiddenActorCalls == [Self.actor])
        #expect(adapter.state.grabbedActors.isEmpty)
    }

    @Test func anActorTheStreamerCannotHoldStaysFree() {
        adapter.holdActor(Self.actor, at: SIMD3(1, 2, 3))
        adapter.holdActor(.player, at: SIMD3(1, 2, 3))
        #expect(host.fakeStreamer.actors.takeRiddenActorCalls == [Self.actor])
        #expect(host.fakeStreamer.actors.steerRiddenActorCalls.isEmpty)
    }

    @Test func aThrownNPCIsKnockedDownAlongTheThrow() {
        host.fakeStreamer.actors.npcTransformResult = Self.moved
        adapter.throwActor(Self.actor, along: SIMD3(1, 0, 0), force: 5)
        adapter.throwActor(Self.actor, along: SIMD3(0, 0, 1), force: 5)
        adapter.throwActor(.player, along: SIMD3(1, 0, 0), force: 5)
        #expect(host.fakeEffectsWorld.knockDownCalls.count == 1)
    }

    @Test func withoutAMarkerOrAStoreNothingIsGuidedOrPlaced() {
        #expect(adapter.guidePath(for: Self.actor) == .noMarker)
        #expect(adapter.guidePath(for: .player) == .noMarker)
        #expect(!adapter.placeHazard(Self.actor, at: .zero))
        #expect(adapter.aimRay(of: .player) == nil)
        #expect(adapter.telekinesisTarget(for: .player, within: 100) == nil)
    }

    @Test func anEndedCastingLightIsForgotten() throws {
        let adapter = adapter
        let held = adapter.heldMagic
        adapter.state.castingLights[CastingLightSlot(caster: Self.actor, hand: .left)] = Self.actor
        held.showCastingLight(
            FormID(0x70), plugin: "base.esm",
            slot: CastingLightSlot(caster: Self.actor, hand: .left), shown: false
        )
        #expect(adapter.state.castingLights.isEmpty)
        held.publishMagicLights()
        let renderer = try #require(FakeRendererPort())
        host.renderer = renderer
        adapter.state.castingLights[CastingLightSlot(caster: Self.actor, hand: .right)] = Self.actor
        held.publishMagicLights()
        #expect(renderer.transientPointLights.isEmpty)
        held.publishSummonFades()
    }

    @Test func theHazardClockStepsOnlyWhileTheWorldRuns() {
        var now = Date(timeIntervalSinceReferenceDate: 100)
        var dependencies = HazardWorldDependencies(
            hazards: { HazardCoordinator() }, combat: host.fakeCombat,
            magic: { preconditionFailure("not read") }, spellHits: { adapter },
            gameSession: { nil }, now: { now }
        )
        #expect(HazardWorldAdapter(dependencies).hazardCause(of: Self.actor) == nil)
        dependencies.actorCause = { _ in .player }
        let hazards = HazardWorldAdapter(dependencies)
        #expect(hazards.hazardCause(of: Self.actor) == .player)
        hazards.tick(paused: false)
        now += 1
        hazards.tick(paused: false)
        #expect(hazards.lastFrame == now)
        hazards.tick(paused: true)
        #expect(hazards.lastFrame == nil)
        #expect(hazards.hazardSpec(for: Self.actor) == nil)
        #expect(hazards.hazardModelPath(for: Self.actor) == nil)
        #expect(hazards.hazardCandidates().isEmpty)
    }
}
