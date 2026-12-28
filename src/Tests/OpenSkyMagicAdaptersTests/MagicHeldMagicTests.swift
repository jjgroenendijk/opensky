// The held magic part holds, throws, and lights actors, and places hazards.

import Foundation
import OpenSkyCombatInterface
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagic
@testable import OpenSkyMagicAdapters
import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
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
        #expect(!adapter.placeHazard(Self.actor, at: .zero, along: SIMD3(1, 0, 0)))
        #expect(adapter.aimRay(of: .player) == nil)
        #expect(adapter.telekinesisTarget(for: .player, within: 100) == nil)
    }

    /// The nearest body on the ray is a trap, which Telekinesis passes over.
    @Test func telekinesisTakesClutterAndWeaponsButNoContainer() throws {
        let session = FakeGameSessionPort()
        session.freeFlyCameraValue = FreeFlyCamera(position: .zero, yaw: 0, pitch: 0)
        host.fakeGameSession = session
        var world = DynamicBodyWorld()
        world.setCell(
            .interior(FormID(0x10)),
            placements: [UInt8(14), 5, 4].enumerated()
                .map { index, layer in
                    DynamicBodyPlacement(
                        key: .generated(UInt64(layer)), reference: FormID(0x77),
                        definition: DynamicBodyDefinition(
                            volumes: [.radial(first: .zero, second: .zero, radius: 10)], mass: 5,
                            collisionLayer: layer
                        ),
                        originPosition: SIMD3(Float(index + 1) * 50, 0, 0),
                        orientation: .identityRotation
                    )
                }
        )
        host.fakeStreamer.dynamicBodiesValue = world
        #expect(adapter.telekinesisTarget(for: .player, within: 500) == .generated(5))

        let fields = InventoryFixture.formIDField("NAME", 0x700)
            + ESMFixture.field("DATA", Data(count: 24))
        host.fakeStreamer.referenceEntryKeyResult = try RuntimeReferenceEntry(
            key: Self.actor, formID: FormID(0x77), isPersistent: false,
            record: .reference(PlacedReference(record: ESMFixture.parseRecord(
                ESMFixture.record("REFR", formID: 0x77, data: fields)
            )))
        )
        let chest = ESMFixture.record("CONT", formID: 0x700, data: Data())
        let runtime = FakeWorldItemRuntimePort()
        runtime.inventory.baselinesValue = try InventoryBaselineResolver.build(from: ESMFile(
            data: ESMFixture.tes4() + ESMFixture.topGroup("CONT", contents: chest)
        ))
        host.fakeInventory.runtime = runtime
        #expect(adapter.telekinesisTarget(for: .player, within: 500) == nil)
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

    /// A hazard with the align flag lies on the ground below it, its Y along the path.
    @Test func aGuideHazardLiesOnTheGroundAlongThePath() {
        var spec = HazardSpec(
            hazard: Self.actor, name: "Guide", spell: nil, radius: 1, lifetime: 5, targetInterval: 1
        )
        host.fakeHazardWorld.hazardSpecResult = spec
        host.fakeHazardWorld.groundHitResult = ShapeSweepHit(
            reference: FormID(1), distance: 32, position: .zero, normal: SIMD3(0, 0, 1),
            startsOverlapping: false, material: nil
        )
        host.fakeHazards.spawnResult = true
        host.fakeEffectsWorld.nextHazardKeyResult = .generated(1)
        let path = SIMD3<Float>(1, 0, 0)
        #expect(adapter.placeHazard(Self.actor, at: .zero, along: path))
        spec.alignsToSurface = true
        host.fakeHazardWorld.hazardSpecResult = spec
        #expect(adapter.placeHazard(Self.actor, at: .zero, along: path))
        #expect(host.fakeHazards.spawnCalls.map(\.surface) == [
            nil, HazardSurface(normal: SIMD3(0, 0, 1), path: path)
        ])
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
        dependencies.isHostile = { $0 == Self.actor && $1 == .player }
        let foes = HazardWorldAdapter(dependencies)
        #expect(foes.actor(Self.actor, isHostileTo: .player))
        #expect(!foes.actor(.player, isHostileTo: Self.actor))
        hazards.tick(paused: false)
        now += 1
        hazards.tick(paused: false)
        #expect(hazards.lastFrame == now)
        hazards.tick(paused: true)
        #expect(hazards.lastFrame == nil)
        #expect(hazards.hazardSpec(for: Self.actor) == nil)
        #expect(hazards.hazardLook(for: Self.actor) == nil)
        #expect(hazards.hazardCandidates().isEmpty)
    }
}
