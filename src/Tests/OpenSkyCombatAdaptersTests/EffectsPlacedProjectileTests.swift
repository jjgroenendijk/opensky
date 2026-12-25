// `PlaceAtMe` with a `PROJ` launches a projectile that carries nothing
// (docs/skyrim/scripting/papyrus-world.md#placing-a-projectile).

import Foundation
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkySessionTesting
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct EffectsPlacedProjectileTests {
    private let host = CombatHost()
    private let bridge = FakePapyrusWorldStateBridgePort()
    private let archery = FakeArcheryRuntimePort()
    private let adapter: EffectsWorldAdapter
    private static let base = ReferenceKey.plugin(name: "base.esm", objectID: 0x700)
    private static let trap = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)

    /// The `DATA` of a missile with a speed of 1000, which makes it fly.
    private static let missileData: Data = {
        var data = Data(count: 0x50)
        data.replaceSubrange(2 ..< 4, with: [1, 0])
        // 1000 as a little-endian float.
        data.replaceSubrange(8 ..< 12, with: [0, 0, 0x7A, 0x44])
        return data
    }()

    init() throws {
        let file = try ESMFixture.plugin(records: [ESMFixture.record(
            "PROJ", formID: 0x700, data: ESMFixture.field("DATA", Self.missileData)
        )])
        host.fakeCombat.items = ItemDefinitionStore(file: file)
        host.fakeCombat.archery = archery
        var state = try ReferenceState(baseline: EffectsTrapControlTests.placedTrap())
        state.transform = ReferenceTransformOverride(
            position: SIMD3(10, 20, 30), rotation: SIMD3(.pi / 6, 0, .pi / 2), scale: 1
        )
        bridge.referenceStateResult = state
        bridge.localFormIDResult = FormID(0x700)
        host.fakeScripts.bridge = bridge
        adapter = EffectsWorldAdapter(game: host, now: { Date(timeIntervalSince1970: 0) })
    }

    @Test func aPlacedProjectileFliesAlongTheReferenceWithAKeyOfItsOwn() throws {
        archery.projectiles.fireResult = LiveProjectile(
            id: 1, shooter: Self.trap, profile: ProjectileProfile(speed: 1000, gravityFactor: 0),
            payload: .bare, launchPosition: .zero, launchDirection: SIMD3(1, 0, 0),
            location: nil, state: ProjectileFlightState(position: .zero, velocity: .zero)
        )
        let placed = try #require(adapter.placeAtMe(Self.base, at: Self.trap, count: 2))
        let calls = archery.projectiles.fireCalls
        #expect(calls.count == 2)
        #expect(calls.last?.shooter.key == placed)
        #expect(calls.first?.shooter.key != placed)
        #expect(calls.allSatisfy { $0.shot.payload == .bare })
        #expect(calls.allSatisfy { $0.shot.profile.speed == 1000 && $0.shot.speedScale == 1 })
        let shooter = try #require(calls.last?.shooter)
        #expect(shooter.origin == SIMD3(10, 20, 30))
        // The heading is east, and a positive x rotation points down.
        #expect(simd_distance(shooter.aim, SIMD3(0.866, 0, -0.5)) < 0.001)
    }

    @Test func aProjectileThatCannotFlyPlacesNothing() {
        #expect(adapter.placeAtMe(Self.base, at: Self.trap, count: 1) == nil)
        #expect(archery.projectiles.fireCalls.count == 1)
        host.fakeCombat.archery = nil
        #expect(adapter.placeAtMe(Self.base, at: Self.trap, count: 1) == nil)
        #expect(archery.projectiles.fireCalls.count == 1)
    }
}
