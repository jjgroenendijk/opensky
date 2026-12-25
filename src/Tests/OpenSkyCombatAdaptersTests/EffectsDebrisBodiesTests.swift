// Debris pieces join the loose bodies of the loaded cells, and actors ignore small debris.

import Foundation
import OpenSkyCombat
@testable import OpenSkyCombatAdapters
import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyPhysics
import OpenSkySessionTesting
import simd
import Testing

@MainActor
struct EffectsDebrisBodiesTests {
    private let host = CombatHost()
    private let debris: EffectsDebrisBodiesAdapter

    init() {
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        debris = EffectsDebrisBodiesAdapter(game: host)
    }

    private func add(at position: SIMD3<Float>) throws -> ReferenceKey? {
        let volume = try #require(DynamicCollisionVolume.box(halfExtents: SIMD3(repeating: 10)))
        return debris.addDebris(
            DynamicBodyDefinition(volumes: [volume], mass: 20),
            at: (position, simd_quatf.identityRotation)
        )
    }

    @Test func aPieceJoinsTheCellItStartsIn() throws {
        let key = try #require(try add(at: SIMD3(5000, 0, 0)))
        #expect(debris.debrisBody(key)?.occupiedCell == .exterior(CellCoordinate(x: 1, y: 0)))
        let effects = EffectsWorldAdapter(game: host, now: { Date(timeIntervalSince1970: 0) })
        #expect(effects.impulseBodies().isEmpty, "debris stands for no reference")
        debris.removeDebris(key)
        #expect(debris.debrisBody(key) == nil)
    }

    @Test func indoorsThePieceNeedsALoadedCell() throws {
        host.fakeStreamer.isInterior = true
        #expect(try add(at: .zero) == nil)
        host.fakeStreamer.currentCellLocation = .interior(FormID(0x10))
        let key = try #require(try add(at: .zero))
        #expect(debris.debrisBody(key)?.occupiedCell == .interior(FormID(0x10)))
    }

    @Test func aRagdollFallsThroughSmallDebris() {
        var small = DynamicBodyScene.box(center: .zero, half: SIMD3(repeating: 10))
        small.layer = DynamicBodyDefinition.smallDebrisLayer
        let crate = DynamicBodyScene.box(
            center: .zero, half: SIMD3(repeating: 10), reference: FormID(7)
        )
        host.fakeStreamer.collision.collisionCandidatesResult = [small, crate]
        let world = RagdollWorldAdapter(game: host).ragdollStepWorld
        #expect(world.staticCandidates(crate.bounds).map(\.reference) == [FormID(7)])
    }
}
