// A passed destruction stage swaps the model, throws debris, sets off its explosion,
// and keeps damaging the object each second while health is left.

import Foundation
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct EffectsDestructionStageTests {
    private let host = CombatHost()
    private let bridge = FakePapyrusWorldStateBridgePort()

    private static let barrel = ReferenceKey.plugin(name: "base.esm", objectID: 0x50)
    private static let blast = ReferenceKey.plugin(name: "base.esm", objectID: 0x60)
    private static let shards = ReferenceKey.plugin(name: "base.esm", objectID: 0x61)

    init() {
        host.fakeScripts.bridge = bridge
    }

    private static func placedState() throws -> ReferenceState {
        var name = Data()
        name.appendUInt32(0x70)
        let fields = ESMFixture.field("NAME", name) + ESMFixture.field("DATA", Data(count: 24))
        let actor = try PlacedActor(record: ESMFixture.parseRecord(
            ESMFixture.record("ACHR", formID: 0x50, data: fields)
        ))
        return ReferenceState(baseline: RuntimeReferenceEntry(
            key: barrel, formID: FormID(0x50), isPersistent: true, record: .actor(actor)
        ))
    }

    @Test func noScriptBridgeDoesNothing() {
        host.fakeScripts.bridge = nil
        var burns = DestructionBurns()
        EffectsDestructionAdapter(game: host).step(1, burns: &burns)
        #expect(burns.perSecond.isEmpty)
    }

    @Test func aStageSwapsTheModelThrowsDebrisAndSetsOffItsBlast() throws {
        let explosions = host.fakeCombat.explosions
        explosions.specForResult = ExplosionSpec(name: "Blast", damage: 10, radius: 100)
        explosions.detonateResult = ExplosionReport(
            name: "Blast", cause: .script, position: .zero, damaged: [:], soundsPlayed: 0,
            imageSpaceStrength: nil, hazardPlaced: false
        )
        bridge.referenceStateResult = try Self.placedState()
        bridge.takeDestructionChangesResult = [DestructionStageChange(
            reference: Self.barrel,
            stages: [
                .init(model: "barrel01.nif", debris: Self.shards, debrisCount: 3),
                .init(selfDamagePerSecond: 4, explosion: Self.blast)
            ]
        )]
        var burns = DestructionBurns()
        EffectsDestructionAdapter(game: host).step(0, burns: &burns)
        let model = host.fakeWorldState.setCalls.first?.component as? ReferenceDamageModel
        #expect(model == ReferenceDamageModel(path: "barrel01.nif", stage: 0))
        #expect(explosions.throwDebrisCalls.count == 1)
        #expect(explosions.detonateCalls.count == 1)
        #expect(burns.perSecond == [Self.barrel: 4])
    }

    /// The barrel stands at (0, 0, 0) and shows a model of its own before the change.
    private func blowUp(atStage stage: Int, burns: inout DestructionBurns) throws {
        let explosions = host.fakeCombat.explosions
        explosions.specForResult = ExplosionSpec(name: "Blast", damage: 10, radius: 100)
        explosions.detonateResult = ExplosionReport(
            name: "Blast", cause: .script, position: .zero, damaged: [:], soundsPlayed: 0,
            imageSpaceStrength: nil, hazardPlaced: false
        )
        bridge.referenceStateResult = try Self.placedState()
        host.fakeWorldState.componentResult = ReferenceDamageModel(path: "barrel.nif", stage: 0)
        var change = DestructionStageChange(
            reference: Self.barrel, stages: [.init(model: "wreck.nif", explosion: Self.blast)]
        )
        change.modelDamageStage = stage
        bridge.takeDestructionChangesResult = [change]
        EffectsDestructionAdapter(game: host).step(0, burns: &burns)
        bridge.takeDestructionChangesResult = []
    }

    @Test func eachActiveBlastNodeOfTheOldModelSetsOneExplosionOff() throws {
        let turn = SIMD3<Float>(0, 0, 0.5)
        var model = ExplosionModelTiming()
        model.markers = [(1, 2, 10), (2, 2, 20), (3, 9, 30)].map { low, high, height in
            ExplosionMarker(
                minimumStage: low, maximumStage: high,
                transform: MatrixMath.placement(
                    position: SIMD3(0, 0, Float(height)), rotation: turn, scale: 1
                )
            )
        }
        host.fakeEffects.explosionModelStateResult = .loaded(model)
        var burns = DestructionBurns()
        try blowUp(atStage: 2, burns: &burns)
        #expect(host.fakeEffects.explosionModelStateCalls == ["barrel.nif"])
        let blasts = host.fakeCombat.explosions.detonateCalls
        #expect(blasts.map(\.position) == [SIMD3(0, 0, 10), SIMD3(0, 0, 20)])
        #expect(blasts.allSatisfy { simd_distance($0.origin.rotation, turn) < 1e-5 })
    }

    @Test func withoutAnActiveNodeThereIsOneExplosionWithTheObjectsRotation() throws {
        var burns = DestructionBurns()
        for state in [ExplosionModelState.failed, .loaded(ExplosionModelTiming())] {
            host.fakeEffects.explosionModelStateResult = state
            try blowUp(atStage: 0, burns: &burns)
        }
        let blasts = host.fakeCombat.explosions.detonateCalls
        #expect(blasts.map(\.position) == [.zero, .zero])
        #expect(blasts.map(\.origin.rotation) == [.zero, .zero])
    }

    @Test func withoutAnActiveNodeTheOldModelsSphereSetsThePlace() throws {
        var model = ExplosionModelTiming()
        model.bound = BoundingSphere(center: SIMD3(0, 0, 500), radius: 20)
        host.fakeEffects.explosionModelStateResult = .loaded(model)
        var burns = DestructionBurns()
        try blowUp(atStage: 0, burns: &burns)
        let place = try #require(host.fakeCombat.explosions.detonateCalls.first?.position)
        #expect((480 ... 500).contains(place.z))
        #expect(abs(place.x) <= 20 && abs(place.y) <= 20)
    }

    @Test func theChangeWaitsForTheOldModel() throws {
        var burns = DestructionBurns()
        host.fakeEffects.explosionModelStateResult = .loading
        try blowUp(atStage: 0, burns: &burns)
        #expect(host.fakeCombat.explosions.detonateCalls.isEmpty)
        #expect(host.fakeWorldState.setCalls.isEmpty, "the old model stays until then")
        host.fakeEffects.explosionModelStateResult = .loaded(ExplosionModelTiming())
        EffectsDestructionAdapter(game: host).step(0, burns: &burns)
        #expect(host.fakeCombat.explosions.detonateCalls.count == 1)
        #expect(burns.waiting.isEmpty)
    }

    @Test func aBurningObjectTakesDamageEachSecondUntilItsHealthIsGone() {
        var burns = DestructionBurns()
        burns.perSecond[Self.barrel] = 4
        let adapter = EffectsDestructionAdapter(game: host)
        bridge.destructionHealthLeftResult = 10
        adapter.step(0.5, burns: &burns)
        #expect(bridge.damageDestructibleCalls.isEmpty)
        adapter.step(0.6, burns: &burns)
        #expect(bridge.damageDestructibleCalls.count == 1)
        bridge.destructionHealthLeftResult = 0
        adapter.step(1, burns: &burns)
        #expect(bridge.damageDestructibleCalls.count == 1)
        #expect(burns.perSecond.isEmpty)
    }
}
