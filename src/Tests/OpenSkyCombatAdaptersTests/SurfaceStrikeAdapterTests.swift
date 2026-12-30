// A swing's strike on a wall or an object, through the combat adapters.
// Rules: docs/skyrim/formats/footstep.md#a-melee-weapon-on-a-wall-or-an-object.

import Foundation
@testable import OpenSkyAudio
import OpenSkyCombat
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkySessionTesting
import simd
import Testing

@MainActor
struct SurfaceStrikeAdapterTests {
    private static let crate = ReferenceKey.plugin(name: "base.esm", objectID: 0x50)
    private static let normal = SIMD3<Float>(-1, 0, 0)

    private let host = CombatHost()
    private let session = FakeGameSessionPort()
    private let records = FakeCombatRecords()

    init() {
        session.freeFlyCameraValue = FreeFlyCamera(position: .zero, yaw: 0, pitch: 0)
        host.gameSession = session
        host.combatRecords = records
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        host.fakeEffects.recordsValue = EffectRecordStore(plugins: [])
        host.fakeEffectsWorld.effects = host.fakeEffects
    }

    private static func impact(hasDecal: Bool) throws -> Impact {
        try Impact(record: ESMFixture.record("IPCT", formID: 0x300, fields: [
            ("DNAM", ESMFixture.u32(hasDecal ? 0x500 : 0x501)),
            ("SNAM", ESMFixture.u32(0x10)),
            ("NAM1", ESMFixture.u32(0x11))
        ]))
    }

    private func strike(seconds: Float, unarmed: Bool = false, hasDecal: Bool = true) throws {
        records.footstepStore = FootstepStore(
            sets: [], footsteps: [], impactDataSets: [], impacts: [],
            textureSets: [TextureSet(
                formID: FormID(0x500), diffusePath: "scratch.dds",
                decal: DecalData(width: 8 ... 8, height: 8 ... 8)
            )]
        )
        session.frameSeconds = seconds
        try CombatWorldAdapter(game: host).run([.strikeSurface(
            SurfaceStrikeImpact(
                impact: Self.impact(hasDecal: hasDecal), normal: Self.normal,
                usesUnarmedSet: unarmed
            ),
            at: SIMD3(90, 0, 112)
        )])
    }

    @Test func aSlowFrameAndTheUnarmedSetLeaveOnlyTheDecal() throws {
        try strike(seconds: 0.042)
        try strike(seconds: 0.043)
        try strike(seconds: 0.042, unarmed: true)
        #expect(host.fakeEffects.showImpactCalls.map { $0.decal?.isAlone } == [false, true, true])
        try strike(seconds: 0.043, hasDecal: false)
        #expect(host.fakeEffects.showImpactCalls.count == 3, "nothing is left to show")
        try strike(seconds: 0.042, hasDecal: false)
        #expect(host.fakeEffects.showImpactCalls.count == 4)
    }

    @Test func bothSoundsPlayTheMainOneFirst() throws {
        let strike = try SurfaceStrikeImpact(
            impact: Self.impact(hasDecal: true), normal: Self.normal, usesUnarmedSet: false
        )
        #expect(strike.sounds == [FormID(0x10), FormID(0x11)])
    }

    /// Each axis alone counts, so a corner of the box is farther away than the distance.
    @Test func theSoundReachIsABox() {
        func isHeard(_ point: SIMD3<Float>) -> Bool {
            SurfaceStrikeImpact.isHeard(at: point, from: SIMD3(100, 0, 0), maximumDistance: 1000)
        }
        #expect(isHeard(SIMD3(1099, 999, -999)))
        #expect(!isHeard(SIMD3(1100, 0, 0)))
        #expect(!isHeard(SIMD3(100, 0, -1000)))
    }

    @Test func theOutputModelOfASoundGivesItsReach() throws {
        records.soundStore = try SoundRecordStore(file: ESMFixture.plugin(records: [
            ESMFixture.record(
                "SNDR",
                formID: 0x10,
                data: ESMFixture.soundDescriptorType
                    + ESMFixture.field("ONAM", ESMFixture.u32(0x20))
            ),
            ESMFixture.record("SNDR", formID: 0x11, data: ESMFixture.soundDescriptorType)
        ]))
        var curve = Data(count: 4)
        curve.appendFloat32(100)
        curve.appendFloat32(500)
        host.fakeEffects.recordsValue = try EffectRecordStore(plugins: [
            (EffectsBasePlugin.name, ESMFixture.plugin(records: [
                ESMFixture.record(
                    "SOPM", formID: 0x20, data: ESMFixture.field("NAM1", Data([1, 0, 0, 0]))
                        + ESMFixture.field("ANAM", curve)
                )
            ]))
        ])
        let sounds = SurfaceStrikeSounds(motion: CombatWorldAdapter(game: host).motion)
        #expect(sounds.isHeard(FormID(0x10), at: SIMD3(499, 499, 0)))
        #expect(!sounds.isHeard(FormID(0x10), at: SIMD3(500, 0, 0)))
        #expect(sounds.isHeard(FormID(0x11), at: SIMD3(9000, 0, 0)))
        host.gameSession = nil
        #expect(sounds.isHeard(FormID(0x10), at: SIMD3(500, 0, 0)))
    }

    @Test func theBallMeetsStaticsAndTheLandButNoWater() {
        func box(_ reference: UInt32, atX middle: Float, layer: UInt8?) -> StaticCollisionShape {
            var shape = StaticCollisionShape(
                reference: FormID(reference),
                transform: MatrixMath.translation(SIMD3(middle, 0, 0)),
                geometry: .box(halfExtents: SIMD3(repeating: 10)),
                bounds: ModelBounds(
                    min: SIMD3(middle - 10, -10, -10), max: SIMD3(middle + 10, 10, 10)
                )
            )
            shape.layer = layer
            return shape
        }
        let movement = CombatWorldAdapter(game: host).movement
        let query = ShapeSweepQuery.sphere(
            center: .zero, radius: 12, direction: SIMD3(1, 0, 0), maximumDistance: 150
        )
        let collision = host.fakeStreamer.collision
        collision.collisionCandidatesResult = [box(1, atX: 60, layer: 11)]
        #expect(movement.strikeSurface(query) == nil)
        collision.collisionCandidatesResult.append(box(2, atX: 120, layer: 1))
        #expect(movement.strikeSurface(query)?.reference == FormID(2))
        collision.terrainCollisionCandidatesResult = [box(3, atX: 90, layer: nil)]
        #expect(movement.strikeSurface(query)?.reference == FormID(3))
    }

    @Test func theObjectsScriptHearsTheHitAndAFixedObjectKeepsItsCause() {
        let runtime = FakePapyrusWorldRuntimePort()
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.runtime = runtime
        host.fakeScripts.bridge = bridge
        let movement = CombatWorldAdapter(game: host).movement
        let hit = ScriptHitEvent(target: Self.crate, aggressor: .player, source: FormID(0x1F4))
        movement.objectWasHit(hit)
        #expect(runtime.queueOnHitCalls == [hit])
        #expect(bridge.setActorCauseCalls.isEmpty)
        #expect(!movement.isGhost(Self.crate))
        bridge.actorFlagsResult = .ghost
        #expect(movement.isGhost(Self.crate))
    }
}
